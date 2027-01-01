// GP-Next 大模组低内存导入覆盖层的静态契约检查。
// 用法：node tool/check_gpnext_large_import.mjs
// 真机行为另由 109MB ZIP 导入验证（原生 prepare/install/read_package_index 日志）。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const assetDir = path.join(root, 'entry/src/main/resources/rawfile/game/assets');
const overrideDir = path.join(root, 'entry/src/main/resources/rawfile/gpnext-overrides');
const etsDir = path.join(root, 'entry/src/main/ets/services/gpnext');
const read = (file) => fs.readFileSync(file, 'utf8');

const overrides = {
  'mod-package-picker-Ck8a92F0.js': ['nativeSnapshotId', 'gp_next_prepare_large_snapshot', 'readBytesAsync'],
  'local-pack-sync-B2iNd-NM.js': ['e.nativeSnapshotId?e:'],
  'pack-install-store-Cdl56WHg.js': ['nativeSnapshotId', 'gp_next_install_prepared_snapshot'],
};

const payloadServer = read(path.join(root, 'entry/src/main/ets/services/web/PayloadServer.ets'));
assert.ok(payloadServer.includes('GP_NEXT_OVERRIDE_DIR'), 'PayloadServer 缺少覆盖目录常量');
assert.ok(payloadServer.includes('rawFilePath.lastIndexOf'),
  'PayloadServer 缺少按 hashed 模块名路由覆盖层的逻辑');

for (const [name, markers] of Object.entries(overrides)) {
  assert.ok(fs.existsSync(path.join(assetDir, name)), `原始负载模块不存在: ${name}`);
  const overridePath = path.join(overrideDir, name);
  assert.ok(fs.existsSync(overridePath), `覆盖模块不存在: ${name}`);
  const override = read(overridePath);
  for (const marker of markers) assert.ok(override.includes(marker), `${name} 缺少标记: ${marker}`);
  assert.ok(payloadServer.includes(`PAYLOAD_DIR + 'assets/${name}'`), `PayloadServer 未登记覆盖模块: ${name}`);
  const checked = spawnSync(process.execPath, ['--check', overridePath], { encoding: 'utf8' });
  assert.equal(checked.status, 0, `${name} 语法检查失败: ${checked.stderr}`);
}

const dispatcher = read(path.join(etsDir, 'GpNextDispatcher.ets'));
for (const command of [
  'gp_next_prepare_large_snapshot',
  'gp_next_read_prepared_snapshot_chunk',
  'gp_next_install_prepared_snapshot',
]) {
  assert.ok(dispatcher.includes(`case '${command}'`), `Dispatcher 缺少命令: ${command}`);
}
assert.ok(dispatcher.includes('this.fsService.readBytes(target)'),
  '原始 read_file 路径应保留给普通小文件');

const ledger = read(path.join(etsDir, 'GpNextPreparedSnapshots.ets'));
assert.ok(ledger.includes('gp-next-pack-snapshot-v1'), '原生 digest 未使用负载快照规范前缀');
assert.ok(ledger.includes('FOLDER_NATIVE_THRESHOLD_BYTES'), '缺少文件夹走原生路径的阈值');
assert.ok(ledger.includes('uniquePath') || ledger.includes('uniquePath 会产出'),
  '缺少重名 ZIP（.zip-2）兼容说明/处理');
assert.ok(!ledger.includes('!/\\.zip$/i.test(resolved)'),
  '不得只按 .zip 后缀判断大包（uniquePath 会产出 .zip-2）');
assert.ok(ledger.includes('readChunk'), '缺少按块读取实现');

const packStore = read(path.join(etsDir, 'GpNextPackStore.ets'));
assert.ok(packStore.includes('installPreparedSnapshot'), 'PackStore 缺少原生安装快照方法');
assert.ok(packStore.includes('copyFileSync'), '原生安装必须逐文件复制，避免整包 base64');

const touchPatch = read(path.join(root, 'entry/src/main/resources/rawfile/touchPatch.js'));
assert.ok(touchPatch.includes('allowFixedShadowUi'), '触摸层缺少 Shadow DOM 面板放行规则');
assert.ok(touchPatch.includes('event.composedPath'), '触摸层缺少 composedPath 深层目标判断');

console.log('GP-Next large import contract: PASS');
console.log('  overrides: ' + Object.keys(overrides).join(', '));
console.log('  native commands: prepare / read chunks / install');
console.log('  touch layer: fixed open Shadow DOM pass-through');
