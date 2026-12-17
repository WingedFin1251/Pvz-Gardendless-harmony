import { fileIo as fs } from '@kit.CoreFileKit';
import { process } from '@kit.ArkTS';
import { bundleManager } from '@kit.AbilityKit';
import { BusinessError, deviceInfo } from '@kit.BasicServicesKit';
import { NativePerf, NativePerfSample } from '../performance/NativePerf';
import { GpNextFsService } from './GpNextFsService';
import { GpNextPathGuard } from './GpNextPathGuard';
import {
  GpNextNativeSnapshot, GpNextSnapshotApp, GpNextSnapshotOs, GpNextSnapshotProcess, GpNextSnapshotSystem
} from './GpNextTypes';

function errorText(err: Object): string {
  const businessError = err as BusinessError;
  if (businessError && businessError.message) {
    return businessError.message;
  }
  return String(err);
}

/**
 * GP-Next 诊断与原生指标：bridge.log 追加/轮转、数据目录摘要、原生性能快照（版本/架构/PID/CPU/内存）。
 * 不解析 Tauri 命令；由 GpNextBridge 保留公开的 summarizeDataDir 与 get_native_performance_snapshot。
 */
export class GpNextDiagnostics {
  private readonly fsService: GpNextFsService;
  private readonly root: string;

  constructor(pathGuard: GpNextPathGuard, fsService: GpNextFsService) {
    this.fsService = fsService;
    this.root = pathGuard.getRoot();
  }

  /**
   * 把一行诊断写进 `<filesDir>/gp-next/logs/bridge.log`（可按需 hdc 拉取）。
   * hilog 流式抓取会被并发 hdc 命令打断、持久化日志又是字典压缩的，所以自带一份。
   * 超过 512KB 轮转成 bridge.log.1（只保留一代，避免无限增长）。
   */
  appendLog(line: string): void {
    try {
      const logDir: string = `${this.root}/logs`;
      const logFile: string = `${logDir}/bridge.log`;
      this.fsService.ensureDir(logDir);
      let size: number = 0;
      try {
        size = fs.statSync(logFile).size;
      } catch (sizeErr) {
        size = 0;
      }
      if (size > 512 * 1024) {
        try {
          fs.renameSync(logFile, `${logDir}/bridge.log.1`);
        } catch (rotateErr) {
          // 轮转失败就继续追加
        }
      }
      const stamp: string = new Date().toISOString();
      const file = fs.openSync(logFile, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.APPEND);
      try {
        fs.writeSync(file.fd, `${stamp} ${line}\n`);
      } finally {
        fs.closeSync(file);
      }
    } catch (logErr) {
      // 日志失败不影响业务
    }
  }

  /** 「打开目录」用：列出 gp-next 下的顶层条目（名字 + 文件数/大小），供壳层展示 */
  summarizeDataDir(): string {
    let names: string[] = [];
    try {
      if (!fs.accessSync(this.root)) {
        return 'gp-next 目录尚未创建';
      }
      names = fs.listFileSync(this.root);
    } catch (err) {
      return `读取 gp-next 目录失败：${errorText(err as Object)}`;
    }
    const rows: string[] = [];
    for (const name of names) {
      const full: string = `${this.root}/${name}`;
      try {
        const stat: fs.Stat = fs.lstatSync(full);
        if (stat.isDirectory()) {
          let count = 0;
          try {
            count = fs.listFileSync(full).length;
          } catch (inner) {
            count = 0;
          }
          rows.push(`${name}/ · ${count} 项`);
        } else {
          rows.push(`${name} · ${this.humanSize(stat.size)}`);
        }
      } catch (err) {
        continue;
      }
    }
    if (rows.length === 0) {
      return 'gp-next 目录为空';
    }
    return `gp-next：${rows.join('　|　')}`;
  }

  private humanSize(bytes: number): string {
    if (bytes >= 1024 * 1024) {
      return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
    }
    if (bytes >= 1024) {
      return `${(bytes / 1024).toFixed(1)} KB`;
    }
    return `${bytes} B`;
  }

  /**
   * 应用版本；取不到返回空串（面板会显示 unavailable，不会渲染成 undefined）。
   * 内部已 try/catch 兜底，本身不抛异常——标注 @throws 反而会让调用点触发
   * ArkTS 28040（Function_may_throw_exceptions_Special_handling_is_required）。
   */
  private appVersion(): string {
    try {
      const info = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
      return info.versionName ? info.versionName : '';
    } catch (err) {
      console.warn(`[gp-next-bridge] 读取应用版本失败: ${errorText(err as Object)}`);
      return '';
    }
  }

  /**
   * 进程 RSS（字节）。
   *
   * HarmonyOS 没有给普通应用查询内存的公开接口（`@ohos.hidebug` 是系统应用专属），
   * 只能试读 /proc/self/statm——第 2 列是驻留页数，页大小按 4K 算。沙箱不允许读时返回 null。
   * 同样内部兜底、不抛异常（原因见 appVersion）。
   */
  private processMemoryBytes(): number | null {
    try {
      const statm: string = fs.readTextSync('/proc/self/statm');
      const parts: string[] = statm.trim().split(' ');
      if (parts.length < 2) {
        return null;
      }
      const pages: number = Number(parts[1]);
      if (!Number.isFinite(pages) || pages <= 0) {
        return null;
      }
      return pages * 4096;
    } catch (err) {
      return null;
    }
  }

  /**
   * 性能页"架构"一行：deviceInfo.abiList 是 ABI 列表（如 "arm64-v8a,armeabi-v7a"），
   * 直接展示会是一串 ABI 名；这里取首项并归一为 CPU 架构名。
   */
  normalizeArch(abiList: string): string {
    const first: string = (abiList || '').split(',')[0].trim();
    if (first.length === 0) {
      return 'unknown';
    }
    if (first === 'arm64-v8a') {
      return 'arm64';
    }
    if (first === 'armeabi-v7a' || first === 'armeabi') {
      return 'arm';
    }
    return first;
  }

  private nativeSnapshot(): GpNextNativeSnapshot {
    // 采样在 taskpool 里做（见 NativePerf），这里只读缓存、不做 IPC
    const sample: NativePerfSample | null = NativePerf.read();
    const hasCpu: boolean = NativePerf.hasValidCpu();
    const sampleOk: boolean = sample !== null && sample.ok;
    const os: GpNextSnapshotOs = {
      name: deviceInfo.osFullName,
      longVersion: deviceInfo.osFullName,
      arch: this.normalizeArch(deviceInfo.abiList)
    };
    const app: GpNextSnapshotApp = { version: this.appVersion() };
    const proc: GpNextSnapshotProcess = {
      pid: process.pid,
      cpuUsage: hasCpu && sample !== null ? sample.cpu * 100 : null,
      cpuStatus: hasCpu ? 'available' : 'warming',
      memoryBytes: sampleOk && sample !== null ? sample.pssKb * 1024 : null
    };
    const system: GpNextSnapshotSystem = {
      cpuUsage: hasCpu && sample !== null ? sample.sysCpu * 100 : null,
      cpuStatus: hasCpu ? 'available' : 'warming',
      usedMemoryBytes: sampleOk && sample !== null ? (sample.totalKb - sample.availKb) * 1024 : null,
      totalMemoryBytes: sampleOk && sample !== null ? sample.totalKb * 1024 : null
    };
    const snapshot: GpNextNativeSnapshot = {
      source: 'harmonyos/arkts',
      status: 'available',
      collectedAtMs: Date.now(),
      os: os,
      app: app,
      process: proc,
      system: system
    };
    return snapshot;
  }

  /** 性能页的原生指标块：触发采样并将快照序列化成 JSON。 */
  nativePerformanceSnapshotJson(): string {
    NativePerf.touch();
    return JSON.stringify(this.nativeSnapshot());
  }
}
