import { cryptoFramework } from '@kit.CryptoArchitectureKit';

/** 生成密码学随机字节，对应 nacl.randomBytes / node:crypto 随机数。 */
export function randomBytes(length: number): Uint8Array {
  if (!Number.isInteger(length) || length < 0) {
    throw new Error(`Invalid random byte length: ${length}`);
  }
  if (length === 0) {
    return new Uint8Array(0);
  }
  return cryptoFramework.createRandom().generateRandomSync(length).data;
}
