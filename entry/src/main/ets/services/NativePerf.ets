/**
 * 性能页「原生指标」的数据源：taskpool 周期采样 + 主线程读缓存。
 *
 * 背景：GP-Next 面板的 `get_native_performance_snapshot` 是**同步**调用，
 * 而 hidebug 的 getCpuUsage / getPss / getSystemCpuUsage / getSystemMemInfo
 * 都是跨进程调用（实测单轮约 11~14 ms，SDK 也要求别放主线程）。
 * 因此这里在 taskpool 里每 1.5s 采一次，桥只返回缓存。
 *
 * 注意：`hidebug.getCpuUsage()` **首次调用恒为 0**（没有上次采样基准），
 * 所以第二次数采之后才认为 CPU 值有效。
 */
import { hidebug } from '@kit.PerformanceAnalysisKit';
import { taskpool } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';

const SAMPLE_INTERVAL_MS: number = 1500;
const IDLE_STOP_MS: number = 10000;

export interface NativePerfSample {
  ok: boolean;
  cpu: number;        // 0~1（进程 CPU）
  pssKb: number;      // 进程 PSS（KB）
  sysCpu: number;     // 0~1（系统 CPU）
  totalKb: number;    // 系统总内存（KB）
  availKb: number;    // 系统可用内存（KB）
  error: string;
}

@Concurrent
function sampleInTask(): string {
  try {
    const cpu: number = hidebug.getCpuUsage();
    const pss: bigint = hidebug.getPss();
    const sysCpu: number = hidebug.getSystemCpuUsage();
    const mem = hidebug.getSystemMemInfo();
    return '1|' + cpu + '|' + pss.toString() + '|' + sysCpu + '|'
      + mem.totalMem.toString() + '|' + mem.availableMem.toString() + '|';
  } catch (e) {
    const err = e as BusinessError;
    const msg: string = (err.code + ':' + err.message).replace(/\|/g, '/');
    return '0||||||' + msg;
  }
}

export class NativePerf {
  private static cache: NativePerfSample | null = null;
  private static sampledAtMs: number = 0;
  private static lastAccessMs: number = 0;
  private static sampleCount: number = 0;
  private static timer: number = -1;

  /** 面板调用快照时触发：保证采样循环在跑（面板关闭 10s 后自动停） */
  public static touch(): void {
    NativePerf.lastAccessMs = Date.now();
    if (NativePerf.timer < 0) {
      NativePerf.timer = setInterval((): void => {
        NativePerf.tick();
      }, SAMPLE_INTERVAL_MS);
      NativePerf.tick();
    }
  }

  /** 主线程只读缓存（同步、无 IPC） */
  public static read(): NativePerfSample | null {
    return NativePerf.cache;
  }

  /** CPU 值是否有效（hidebug 首次采样恒为 0，需等第二次） */
  public static hasValidCpu(): boolean {
    return NativePerf.sampleCount >= 2 && NativePerf.cache !== null && NativePerf.cache.ok;
  }

  private static tick(): void {
    const now: number = Date.now();
    if (now - NativePerf.lastAccessMs > IDLE_STOP_MS) {
      if (NativePerf.timer >= 0) {
        clearInterval(NativePerf.timer);
        NativePerf.timer = -1;
      }
      return;
    }
    taskpool.execute(sampleInTask).then((raw: Object): void => {
      const parsed: NativePerfSample | null = NativePerf.parse(String(raw));
      if (parsed !== null) {
        NativePerf.cache = parsed;
        NativePerf.sampledAtMs = Date.now();
        NativePerf.sampleCount++;
      }
    }).catch((err: BusinessError): void => {
      console.warn(`[perf] 采样失败: code=${err.code}, message=${err.message}`);
    });
  }

  private static parse(raw: string): NativePerfSample | null {
    const parts: string[] = raw.split('|');
    if (parts.length < 7) {
      return null;
    }
    const ok: boolean = parts[0] === '1';
    const result: NativePerfSample = {
      ok: ok,
      cpu: ok ? Number(parts[1]) : 0,
      pssKb: ok ? Number(parts[2]) : 0,
      sysCpu: ok ? Number(parts[3]) : 0,
      totalKb: ok ? Number(parts[4]) : 0,
      availKb: ok ? Number(parts[5]) : 0,
      error: parts[6]
    };
    return result;
  }
}
