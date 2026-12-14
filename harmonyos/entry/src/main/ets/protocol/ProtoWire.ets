/**
 * 纯 ArkTS 零外部依赖 Protobuf 二进制线协议编解码器（无 @kit.* 导入，支持本地单元测试与真机运行）
 */

export const WIRE_VARINT = 0;
export const WIRE_FIXED64 = 1;
export const WIRE_LENGTH_DELIMITED = 2;
export const WIRE_FIXED32 = 5;

export interface ProtoTag {
  fieldNumber: number;
  wireType: number;
}

const B64_ALPHABET = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';

/**
 * 将字符串编码为 UTF-8 字节序列（兼容四字节 Emoji 代理对）
 */
export function utf8Encode(text: string): Uint8Array {
  const bytes: number[] = [];
  for (let i = 0; i < text.length; i++) {
    const code = text.charCodeAt(i);
    if (code < 0x80) {
      bytes.push(code);
    } else if (code < 0x800) {
      bytes.push(0xc0 | (code >> 6), 0x80 | (code & 0x3f));
    } else if (code >= 0xd800 && code <= 0xdbff && i + 1 < text.length) {
      const next = text.charCodeAt(i + 1);
      if (next >= 0xdc00 && next <= 0xdfff) {
        const cp = 0x10000 + ((code - 0xd800) << 10) + (next - 0xdc00);
        bytes.push(
          0xf0 | (cp >> 18),
          0x80 | ((cp >> 12) & 0x3f),
          0x80 | ((cp >> 6) & 0x3f),
          0x80 | (cp & 0x3f)
        );
        i++;
      } else {
        bytes.push(0xef, 0xbf, 0xbd);
      }
    } else if (code >= 0xdc00 && code <= 0xdfff) {
      bytes.push(0xef, 0xbf, 0xbd);
    } else {
      bytes.push(0xe0 | (code >> 12), 0x80 | ((code >> 6) & 0x3f), 0x80 | (code & 0x3f));
    }
  }
  return new Uint8Array(bytes);
}

/**
 * 将 UTF-8 字节序列解码为字符串（支持多字节字符与 Emoji 代理对）
 */
export function utf8Decode(bytes: Uint8Array): string {
  let out = '';
  let i = 0;
  while (i < bytes.length) {
    const b0 = bytes[i];
    if (b0 < 0x80) {
      out += String.fromCharCode(b0);
      i++;
    } else if ((b0 & 0xe0) === 0xc0 && i + 1 < bytes.length) {
      const b1 = bytes[i + 1];
      if ((b1 & 0xc0) === 0x80) {
        const cp = ((b0 & 0x1f) << 6) | (b1 & 0x3f);
        out += String.fromCharCode(cp);
        i += 2;
      } else {
        out += '\uFFFD';
        i++;
      }
    } else if ((b0 & 0xf0) === 0xe0 && i + 2 < bytes.length) {
      const b1 = bytes[i + 1];
      const b2 = bytes[i + 2];
      if ((b1 & 0xc0) === 0x80 && (b2 & 0xc0) === 0x80) {
        const cp = ((b0 & 0x0f) << 12) | ((b1 & 0x3f) << 6) | (b2 & 0x3f);
        out += String.fromCharCode(cp);
        i += 3;
      } else {
        out += '\uFFFD';
        i++;
      }
    } else if ((b0 & 0xf8) === 0xf0 && i + 3 < bytes.length) {
      const b1 = bytes[i + 1];
      const b2 = bytes[i + 2];
      const b3 = bytes[i + 3];
      if ((b1 & 0xc0) === 0x80 && (b2 & 0xc0) === 0x80 && (b3 & 0xc0) === 0x80) {
        const cp = ((b0 & 0x07) << 18) | ((b1 & 0x3f) << 12) | ((b2 & 0x3f) << 6) | (b3 & 0x3f);
        if (cp <= 0x10ffff) {
          out += String.fromCodePoint(cp);
        } else {
          out += '\uFFFD';
        }
        i += 4;
      } else {
        out += '\uFFFD';
        i++;
      }
    } else {
      out += '\uFFFD';
      i++;
    }
  }
  return out;
}

/**
 * 纯 ArkTS Base64 编码
 */
export function base64Encode(bytes: Uint8Array): string {
  let out = '';
  for (let i = 0; i < bytes.length; i += 3) {
    const b0 = bytes[i];
    const has1 = i + 1 < bytes.length;
    const has2 = i + 2 < bytes.length;
    const b1 = has1 ? bytes[i + 1] : 0;
    const b2 = has2 ? bytes[i + 2] : 0;
    out += B64_ALPHABET.charAt(b0 >> 2);
    out += B64_ALPHABET.charAt(((b0 & 0x03) << 4) | (b1 >> 4));
    out += has1 ? B64_ALPHABET.charAt(((b1 & 0x0f) << 2) | (b2 >> 6)) : '=';
    out += has2 ? B64_ALPHABET.charAt(b2 & 0x3f) : '=';
  }
  return out;
}

/**
 * 纯 ArkTS Base64 解码（兼容 URL 安全变体 - / _ 与缺省补齐）
 */
export function base64Decode(raw: string): Uint8Array {
  const clean = raw.replace(/-/g, '+').replace(/_/g, '/').replace(/\s+/g, '');
  if (clean.length === 0) {
    return new Uint8Array(0);
  }
  const out: number[] = [];
  for (let i = 0; i < clean.length; i += 4) {
    const c0 = clean.charAt(i);
    const c1 = i + 1 < clean.length ? clean.charAt(i + 1) : 'A';
    const c2 = i + 2 < clean.length ? clean.charAt(i + 2) : '=';
    const c3 = i + 3 < clean.length ? clean.charAt(i + 3) : '=';

    const v0 = B64_ALPHABET.indexOf(c0);
    const v1 = B64_ALPHABET.indexOf(c1);
    const v2 = c2 === '=' ? -1 : B64_ALPHABET.indexOf(c2);
    const v3 = c3 === '=' ? -1 : B64_ALPHABET.indexOf(c3);

    if (v0 < 0 || v1 < 0) {
      continue;
    }
    out.push((v0 << 2) | (v1 >> 4));
    if (v2 >= 0) {
      out.push(((v1 & 0x0f) << 4) | (v2 >> 2));
      if (v3 >= 0) {
        out.push(((v2 & 0x03) << 6) | v3);
      }
    }
  }
  return new Uint8Array(out);
}

/**
 * Protobuf 二进制序列化写入器
 */
export class ProtoWriter {
  private buf: Uint8Array;
  private pos: number = 0;

  constructor(initialCapacity: number = 128) {
    this.buf = new Uint8Array(initialCapacity);
  }

  private ensureCapacity(extra: number): void {
    const needed = this.pos + extra;
    if (needed <= this.buf.length) {
      return;
    }
    let nextCap = this.buf.length * 2;
    while (nextCap < needed) {
      nextCap *= 2;
    }
    const next = new Uint8Array(nextCap);
    next.set(this.buf.subarray(0, this.pos), 0);
    this.buf = next;
  }

  private writeByte(b: number): void {
    this.ensureCapacity(1);
    this.buf[this.pos] = b & 0xff;
    this.pos++;
  }

  private writeRawBytes(data: Uint8Array): void {
    if (data.length === 0) {
      return;
    }
    this.ensureCapacity(data.length);
    this.buf.set(data, this.pos);
    this.pos += data.length;
  }

  /**
   * 写入无符号/大整数 Varint（使用除法/取模避免 JS 32 位移位截断）
   */
  writeRawVarint(value: number): void {
    if (value < 0) {
      // 负数按 64-bit 二进制补码编码为 10 字节 varint
      this.writeNegative64Varint(value);
      return;
    }
    let v = Math.floor(value);
    while (v >= 0x80) {
      this.writeByte((v % 0x80) | 0x80);
      v = Math.floor(v / 0x80);
    }
    this.writeByte(v & 0x7f);
  }

  private writeNegative64Varint(value: number): void {
    // 计算 64 位二进制补码的低 32 位与高 32 位
    const valInt = Math.trunc(value);
    const low = valInt >>> 0;
    const high = 0xffffffff;
    let lo = low;
    let hi = high;
    for (let i = 0; i < 9; i++) {
      const byteVal = lo & 0x7f;
      this.writeByte(byteVal | 0x80);
      lo = ((lo >>> 7) | ((hi & 0x7f) << 25)) >>> 0;
      hi = hi >>> 7;
    }
    this.writeByte(lo & 0x01);
  }

  writeTag(fieldNumber: number, wireType: number): void {
    const tag = fieldNumber * 8 + (wireType & 0x07);
    this.writeRawVarint(tag);
  }

  writeVarint(fieldNumber: number, value: number, writeIfZero: boolean = false): void {
    if (!writeIfZero && value === 0) {
      return;
    }
    this.writeTag(fieldNumber, WIRE_VARINT);
    this.writeRawVarint(value);
  }

  writeInt32(fieldNumber: number, value: number, writeIfZero: boolean = false): void {
    this.writeVarint(fieldNumber, value, writeIfZero);
  }

  writeUInt32(fieldNumber: number, value: number, writeIfZero: boolean = false): void {
    if (!writeIfZero && value === 0) {
      return;
    }
    this.writeTag(fieldNumber, WIRE_VARINT);
    this.writeRawVarint(value >>> 0);
  }

  writeBool(fieldNumber: number, value: boolean, writeIfFalse: boolean = false): void {
    if (!writeIfFalse && !value) {
      return;
    }
    this.writeTag(fieldNumber, WIRE_VARINT);
    this.writeByte(value ? 1 : 0);
  }

  writeBytes(fieldNumber: number, data: Uint8Array, writeIfEmpty: boolean = false): void {
    if (!writeIfEmpty && data.length === 0) {
      return;
    }
    this.writeTag(fieldNumber, WIRE_LENGTH_DELIMITED);
    this.writeRawVarint(data.length);
    this.writeRawBytes(data);
  }

  writeString(fieldNumber: number, text: string, writeIfEmpty: boolean = false): void {
    if (!writeIfEmpty && text.length === 0) {
      return;
    }
    const encoded = utf8Encode(text);
    this.writeTag(fieldNumber, WIRE_LENGTH_DELIMITED);
    this.writeRawVarint(encoded.length);
    this.writeRawBytes(encoded);
  }

  writeMessage(fieldNumber: number, encodedSubMessage: Uint8Array, writeIfEmpty: boolean = false): void {
    if (!writeIfEmpty && encodedSubMessage.length === 0) {
      return;
    }
    this.writeTag(fieldNumber, WIRE_LENGTH_DELIMITED);
    this.writeRawVarint(encodedSubMessage.length);
    this.writeRawBytes(encodedSubMessage);
  }

  toBytes(): Uint8Array {
    return this.buf.slice(0, this.pos);
  }
}

/**
 * Protobuf 二进制反序列化读取器
 */
export class ProtoReader {
  private readonly data: Uint8Array;
  private pos: number = 0;

  constructor(data: Uint8Array) {
    this.data = data;
  }

  hasMore(): boolean {
    return this.pos < this.data.length;
  }

  readTag(): ProtoTag | null {
    if (this.pos >= this.data.length) {
      return null;
    }
    const raw = this.readRawVarintNumber();
    const wireType = raw & 0x07;
    const fieldNumber = Math.floor(raw / 8);
    if (fieldNumber <= 0) {
      return null;
    }
    return { fieldNumber: fieldNumber, wireType: wireType };
  }

  /**
   * 读取最多 53-bit 精度的无符号 Varint（64-bit 负数走专用 readSignedVarint）
   */
  readRawVarintNumber(): number {
    let result = 0;
    let multiplier = 1;
    let count = 0;
    while (this.pos < this.data.length && count < 10) {
      const b = this.data[this.pos];
      this.pos++;
      result += (b & 0x7f) * multiplier;
      if ((b & 0x80) === 0) {
        return result;
      }
      multiplier *= 128;
      count++;
    }
    return result;
  }

  readInt32(): number {
    let low = 0;
    for (let shift = 0; shift < 32 && this.pos < this.data.length; shift += 7) {
      const b = this.data[this.pos];
      this.pos++;
      low = (low | ((b & 0x7f) << shift)) | 0;
      if ((b & 0x80) === 0) {
        return low | 0;
      }
    }
    // 消耗 64-bit 负数编码剩余高位字节
    let count = 5;
    while (this.pos < this.data.length && count < 10) {
      const b = this.data[this.pos];
      this.pos++;
      count++;
      if ((b & 0x80) === 0) {
        break;
      }
    }
    return low | 0;
  }

  readBool(): boolean {
    return this.readRawVarintNumber() !== 0;
  }

  readFloat(): number {
    if (this.pos + 4 > this.data.length) {
      this.pos = this.data.length;
      return 0;
    }
    const slice = this.data.slice(this.pos, this.pos + 4);
    this.pos += 4;
    const dv = new DataView(slice.buffer, slice.byteOffset, 4);
    return dv.getFloat32(0, true);
  }

  readDouble(): number {
    if (this.pos + 8 > this.data.length) {
      this.pos = this.data.length;
      return 0;
    }
    const slice = this.data.slice(this.pos, this.pos + 8);
    this.pos += 8;
    const dv = new DataView(slice.buffer, slice.byteOffset, 8);
    return dv.getFloat64(0, true);
  }

  readBytes(): Uint8Array {
    const len = this.readRawVarintNumber();
    if (len <= 0 || this.pos >= this.data.length) {
      return new Uint8Array(0);
    }
    const end = Math.min(this.data.length, this.pos + len);
    const out = this.data.slice(this.pos, end);
    this.pos = end;
    return out;
  }

  readString(): string {
    const bytes = this.readBytes();
    if (bytes.length === 0) {
      return '';
    }
    return utf8Decode(bytes);
  }

  readSubReader(): ProtoReader {
    return new ProtoReader(this.readBytes());
  }

  /**
   * 兼容读取 repeated int32/uint32（自动支持 packed 与逐项编码）
   */
  readPackedVarints(wireType: number, target: number[]): void {
    if (wireType === WIRE_VARINT) {
      target.push(this.readRawVarintNumber());
      return;
    }
    if (wireType === WIRE_LENGTH_DELIMITED) {
      const sub = this.readSubReader();
      while (sub.hasMore()) {
        target.push(sub.readRawVarintNumber());
      }
      return;
    }
    this.skipField(wireType);
  }

  skipField(wireType: number): void {
    switch (wireType) {
      case WIRE_VARINT:
        this.readRawVarintNumber();
        break;
      case WIRE_FIXED64:
        this.pos = Math.min(this.data.length, this.pos + 8);
        break;
      case WIRE_LENGTH_DELIMITED: {
        const len = this.readRawVarintNumber();
        if (len > 0) {
          this.pos = Math.min(this.data.length, this.pos + len);
        }
        break;
      }
      case WIRE_FIXED32:
        this.pos = Math.min(this.data.length, this.pos + 4);
        break;
      default:
        this.pos = this.data.length;
        break;
    }
  }
}
