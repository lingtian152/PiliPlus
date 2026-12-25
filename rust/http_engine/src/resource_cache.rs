use serde::Deserialize;
use std::{
    fs,
    path::{Path, PathBuf},
};

#[derive(Debug, Deserialize)]
pub struct MeasureSpec {
    pub path: PathBuf,
    #[serde(default)]
    pub exclude: Option<PathBuf>,
}

fn canonical_or_raw(path: &Path) -> PathBuf {
    path.canonicalize().unwrap_or_else(|_| path.to_path_buf())
}

fn is_excluded(child: &Path, excluded_canonical: Option<&Path>) -> bool {
    excluded_canonical.is_some_and(|excluded| {
        if child == excluded {
            true
        } else {
            child.canonicalize().is_ok_and(|c| c == excluded)
        }
    })
}

fn walk(path: &Path, excluded: Option<&Path>, total: &mut u64) -> Result<(), String> {
    let excluded_canonical = excluded.map(canonical_or_raw);
    let mut pending = vec![path.to_path_buf()];
    while let Some(directory) = pending.pop() {
        let is_root = directory == path;
        let entries = fs::read_dir(&directory)
            .map_err(|e| format!("cannot read {}: {e}", directory.display()))?;
        for entry in entries {
            let entry = entry.map_err(|e| format!("cannot read directory entry: {e}"))?;
            let child = entry.path();
            if is_root && is_excluded(&child, excluded_canonical.as_deref()) {
                continue;
            }
            let kind = entry
                .file_type()
                .map_err(|e| format!("cannot inspect {}: {e}", child.display()))?;
            if kind.is_dir() {
                pending.push(child);
            } else if kind.is_file() {
                *total = total.saturating_add(
                    entry
                        .metadata()
                        .map_err(|e| format!("cannot inspect {}: {e}", child.display()))?
                        .len(),
                );
            }
        }
    }
    Ok(())
}

pub fn measure(path: &Path, excluded: Option<&Path>) -> Result<u64, String> {
    if !path.exists() {
        return Ok(0);
    }
    let mut total = 0;
    walk(path, excluded, &mut total)?;
    Ok(total)
}

pub fn clear_children(path: &Path, excluded: Option<&Path>) -> Result<(), String> {
    if !path.exists() {
        return Ok(());
    }
    let excluded_canonical = excluded.map(canonical_or_raw);
    let entries = fs::read_dir(path).map_err(|e| format!("cannot read {}: {e}", path.display()))?;
    for entry in entries {
        let entry = entry.map_err(|e| format!("cannot read directory entry: {e}"))?;
        let child = entry.path();
        if is_excluded(&child, excluded_canonical.as_deref()) {
            continue;
        }
        let kind = entry
            .file_type()
            .map_err(|e| format!("cannot inspect {}: {e}", child.display()))?;
        let result = if kind.is_dir() {
            fs::remove_dir_all(&child)
        } else {
            fs::remove_file(&child)
        };
        result.map_err(|e| format!("cannot remove {}: {e}", child.display()))?;
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn temp_dir() -> PathBuf {
        std::env::temp_dir().join(format!("piliplus-cache-{}", uuid::Uuid::new_v4()))
    }

    #[test]
    fn measures_and_clears_children_while_preserving_exclude() {
        let root = temp_dir();
        let excluded = root.join("keep");
        fs::create_dir_all(&excluded).unwrap();
        fs::write(root.join("a.bin"), [0u8; 8]).unwrap();
        fs::write(excluded.join("b.bin"), [0u8; 4]).unwrap();
        fs::create_dir_all(root.join("nested")).unwrap();
        fs::write(root.join("nested/c.bin"), [0u8; 16]).unwrap();

        assert_eq!(measure(&root, Some(&excluded)).unwrap(), 24);

        clear_children(&root, Some(&excluded)).unwrap();
        assert!(excluded.join("b.bin").exists());
        assert!(!root.join("a.bin").exists());
        assert!(!root.join("nested").exists());

        let _ = fs::remove_dir_all(root);
    }
}
