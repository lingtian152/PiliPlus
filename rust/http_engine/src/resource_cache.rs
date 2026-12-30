//! 缓存目录工具：负责递归统计目录大小，以及清理目录下的内容。
//! 实际缓存目录由 Dart 传入；这里不保存全局目录配置，也不决定何时清缓存。

use serde::Deserialize;

use std::{
    fs,
    path::{Path, PathBuf},
    sync::Mutex,
    time::{Duration, SystemTime},
};

use once_cell::sync::Lazy;
use tokio::task::JoinHandle;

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


/// 定时清理任务的配置。只扫描应用临时目录，并跳过 exclude 指定的缓存子目录。
#[derive(Debug, Deserialize)]
pub struct JanitorSpec {
    pub path: PathBuf,
    #[serde(default)]
    pub exclude: Option<PathBuf>,
    /// 文件超过这个年龄才会删除，避免误删正在使用的临时资源。
    #[serde(default = "default_max_age_secs")]
    pub max_age_secs: u64,
    /// 两次清理之间的间隔。
    #[serde(default = "default_interval_secs")]
    pub interval_secs: u64,
}

fn default_max_age_secs() -> u64 { 7 * 24 * 60 * 60 }
fn default_interval_secs() -> u64 { 24 * 60 * 60 }

/// 全局只允许一个清理任务，避免重复启动多个定时器扫描同一个目录。
static JANITOR: Lazy<Mutex<Option<JoinHandle<()>>>> = Lazy::new(|| Mutex::new(None));

/// 启动后台缓存清理任务。任务运行在共享 Tokio runtime 上，不依赖 Flutter 页面存活。
pub fn start_janitor(spec: JanitorSpec) -> Result<(), String> {
    if !spec.path.exists() || !spec.path.is_dir() {
        return Err(format!("cache janitor path is not a directory: {}", spec.path.display()));
    }
    if spec.max_age_secs == 0 || spec.interval_secs == 0 {
        return Err("cache janitor durations must be greater than zero".to_owned());
    }

    let mut slot = JANITOR.lock().map_err(|_| "cache janitor lock poisoned")?;
    if slot.as_ref().is_some_and(|task| !task.is_finished()) {
        return Ok(());
    }

    let root = spec.path;
    let excluded = spec.exclude;
    let max_age = Duration::from_secs(spec.max_age_secs);
    let interval_duration = Duration::from_secs(spec.interval_secs.max(60));
    let runtime = super::runtime()?;
    let task = runtime.spawn(async move {
        let mut interval = tokio::time::interval(interval_duration);
        loop {
            interval.tick().await;
            let root = root.clone();
            let excluded = excluded.clone();
            let _ = tokio::task::spawn_blocking(move || {
                let _ = prune_old_entries(&root, excluded.as_deref(), max_age);
            }).await;
        }
    });
    *slot = Some(task);
    Ok(())
}

/// 停止定时清理任务。正常退出时调用；强制杀进程时由操作系统回收任务资源。
pub fn stop_janitor() {
    if let Ok(mut slot) = JANITOR.lock() {
        if let Some(task) = slot.take() {
            task.abort();
        }
    }
}

/// 递归删除超过 max_age 的文件；目录只有在变空且自身也已过期时才删除。
/// 符号链接不会被跟随，避免清理任务越过缓存根目录删除其他位置的数据。
fn prune_old_entries(
    root: &Path,
    excluded: Option<&Path>,
    max_age: Duration,
) -> Result<(), String> {
    let now = SystemTime::now();
    prune_directory(root, root, excluded, max_age, now)
}

fn prune_directory(
    root: &Path,
    directory: &Path,
    excluded: Option<&Path>,
    max_age: Duration,
    now: SystemTime,
) -> Result<(), String> {
    for entry in fs::read_dir(directory).map_err(|e| format!("cannot read {}: {e}", directory.display()))? {
        let entry = entry.map_err(|e| format!("cannot read cache entry: {e}"))?;
        let path = entry.path();
        if directory == root && excluded.is_some_and(|excluded| same_path(&path, excluded)) {
            continue;
        }
        let kind = entry.file_type().map_err(|e| format!("cannot inspect {}: {e}", path.display()))?;
        if kind.is_symlink() {
            continue;
        }
        if kind.is_dir() {
            prune_directory(root, &path, excluded, max_age, now)?;
            let metadata = fs::metadata(&path).map_err(|e| format!("cannot inspect {}: {e}", path.display()))?;
            let old_enough = metadata.modified().ok()
                .and_then(|modified| now.duration_since(modified).ok())
                .is_some_and(|age| age >= max_age);
            if old_enough && fs::read_dir(&path)
                .map_err(|e| format!("cannot inspect {}: {e}", path.display()))?
                .next().is_none()
            {
                let _ = fs::remove_dir(&path);
            }
        } else if kind.is_file() {
            let old_enough = entry.metadata().ok()
                .and_then(|metadata| metadata.modified().ok())
                .and_then(|modified| now.duration_since(modified).ok())
                .is_some_and(|age| age >= max_age);
            if old_enough {
                let _ = fs::remove_file(&path);
            }
        }
    }
    Ok(())
}
