//! 缓存目录工具：负责递归统计目录大小，以及清理目录下的内容。
//! 实际缓存目录由 Dart 传入；这里不保存全局目录配置，也不决定何时清缓存。

use serde::Deserialize;

use std::{
    fs,
    path::{Path, PathBuf},
};

#[derive(Debug, Deserialize)]
/// 从 Dart 传来的目录统计/清理参数，路径以应用实际缓存目录为准。
pub struct MeasureSpec {
    pub path: PathBuf,
    #[serde(default)]
    pub exclude: Option<PathBuf>,
}

fn same_path(left: &Path, right: &Path) -> bool {
    match (left.canonicalize(), right.canonicalize()) {
        (Ok(left), Ok(right)) => left == right,
        _ => left == right,
    }
}

fn walk(path: &Path, excluded: Option<&Path>, total: &mut u64) -> Result<(), String> {
    let mut pending = vec![path.to_path_buf()];
    while let Some(directory) = pending.pop() {
        let entries = fs::read_dir(&directory)
            .map_err(|e| format!("cannot read {}: {e}", directory.display()))?;
        for entry in entries {
            let entry = entry.map_err(|e| format!("cannot read directory entry: {e}"))?;
            let child = entry.path();
            if directory == path
                && excluded.is_some_and(|excluded| same_path(&child, excluded))
            {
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

/// 递归计算目录内文件总字节数。`excluded` 子目录（如需保留的数据）不会计入。
pub fn measure(path: &Path, excluded: Option<&Path>) -> Result<u64, String> {
    if !path.exists() {
        return Ok(0);
    }
    let mut total = 0;
    walk(path, excluded, &mut total)?;
    Ok(total)
}

/// 删除指定目录的子项，但保留目录本身以及 `excluded` 指定的路径。
/// 注意：这是实际删除操作，调用方必须确保传入的是应用缓存目录，而非用户文件目录。
pub fn clear_children(path: &Path, excluded: Option<&Path>) -> Result<(), String> {
    if !path.exists() {
        return Ok(());
    }
    let entries = fs::read_dir(path).map_err(|e| format!("cannot read {}: {e}", path.display()))?;
    for entry in entries {
        let entry = entry.map_err(|e| format!("cannot read directory entry: {e}"))?;
        let child = entry.path();
        if excluded.is_some_and(|excluded| same_path(&child, excluded)) {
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
