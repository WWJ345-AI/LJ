import subprocess, os, sys

GIT = r'C:\Users\王文杰\Tools\PortableGit\cmd\git.exe'
REPO = r'D:\桌面\LCFloatingMenu-Dev'
OLD = '678db7c'

KEEP = {
    'LCOrbitSharedTweaksViewController.h', 'LCOrbitSharedTweaksViewController.m',
    'LCOrbitTweakAudit.h', 'LCOrbitTweakAudit.m',
    'LCOrbitTweakCenter.h', 'LCOrbitTweakCenter.m',
    'LCOrbitTweakCenterViews.h', 'LCOrbitTweakCenterViews.m',
    'LCOrbitTweakSync.h', 'LCOrbitTweakSync.m',
}

MAPS = [
    (os.path.join(REPO, 'src', 'LCFloatingMenu'), 'LCFloatingMenu'),
    (os.path.join(REPO, 'src', 'LCOrbit', 'Core'), 'LCOrbit/Core'),
]

def git(*args):
    return subprocess.run([GIT, '-C', REPO] + list(args), capture_output=True)

restored, kept, deleted, missing = [], [], [], []

for cur_dir, old_prefix in MAPS:
    old_files = git('ls-tree', '--name-only', OLD, old_prefix + '/').stdout.decode('utf-8').split()
    old_names = {os.path.basename(p) for p in old_files if p.endswith(('.m', '.h'))}
    for name in sorted(old_names):
        # 1.1.7 有但当前树没有的 -> 恢复
        cur = os.path.join(cur_dir, name)
        if not os.path.exists(cur):
            blob = git('show', '%s:%s/%s' % (OLD, old_prefix, name))
            if blob.returncode == 0:
                with open(cur, 'wb') as f:
                    f.write(blob.stdout)
                missing.append(name)
    for name in sorted(os.listdir(cur_dir)):
        if not name.endswith(('.m', '.h')):
            continue
        cur = os.path.join(cur_dir, name)
        old_path = '%s/%s' % (old_prefix, name)
        exists = git('cat-file', '-e', '%s:%s' % (OLD, old_path)).returncode == 0
        if exists:
            blob = git('show', '%s:%s' % (OLD, old_path))
            if blob.returncode != 0:
                print('!! 读取失败', old_path); sys.exit(1)
            with open(cur, 'wb') as f:
                f.write(blob.stdout)
            restored.append(name)
        elif name in KEEP:
            kept.append(name)
        else:
            os.remove(cur)
            deleted.append(name)

print('回退到1.1.7:', len(restored), '个文件')
print('保留(插件管理):', len(kept), '个 ->', ', '.join(sorted(kept)))
print('删除(1.1.8+新增):', ', '.join(sorted(deleted)))
print('补齐(1.1.7有当前没有):', ', '.join(sorted(missing)) if missing else '无')
