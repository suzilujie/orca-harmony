/**
 * 键值存储后端（key-value backend）：给持久化模块用的最小同步接口。
 * 生产用 preferences 实现（preferences-backend.ets），测试用内存实现。
 */

export interface KeyValueBackend {
  get(key: string): string | null;
  set(key: string, value: string): void;
  remove(key: string): void;
}

export class MemoryKeyValueBackend implements KeyValueBackend {
  private readonly values: Map<string, string> = new Map();

  get(key: string): string | null {
    const value = this.values.get(key);
    return value !== undefined ? value : null;
  }

  set(key: string, value: string): void {
    this.values.set(key, value);
  }

  remove(key: string): void {
    this.values.delete(key);
  }
}
