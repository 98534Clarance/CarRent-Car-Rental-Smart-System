const maxImageBytes = 6 * 1024 * 1024;

export async function readBoundedBody(
  req: Request,
  limit: number,
  signal: AbortSignal,
): Promise<unknown> {
  const declaredLength = req.headers.get("content-length");
  if (
    declaredLength &&
    (!/^\d+$/.test(declaredLength) || Number(declaredLength) > limit)
  ) {
    throw new RangeError("Request too large");
  }
  if (!req.body) throw new SyntaxError("Missing request body");
  const reader = req.body.getReader();
  const chunks: Uint8Array[] = [];
  let size = 0;
  const abort = () => {
    void reader.cancel();
  };
  signal.addEventListener("abort", abort, { once: true });
  try {
    while (true) {
      if (signal.aborted) throw new Error("Timed out");
      const { done, value } = await reader.read();
      if (signal.aborted) throw new Error("Timed out");
      if (done) break;
      size += value.length;
      if (size > limit) throw new RangeError("Request too large");
      chunks.push(value);
    }
    const bytes = new Uint8Array(size);
    let offset = 0;
    for (const chunk of chunks) {
      bytes.set(chunk, offset);
      offset += chunk.length;
    }
    return JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(bytes));
  } finally {
    signal.removeEventListener("abort", abort);
    void reader.cancel();
  }
}

export function isValidImageRequest(
  body: unknown,
): body is { image_base64: string } {
  if (!body || typeof body !== "object" || Array.isArray(body)) return false;
  const input = body as Record<string, unknown>;
  if (
    Object.keys(input).length !== 1 || typeof input.image_base64 !== "string"
  ) return false;
  const encoded = input.image_base64;
  if (
    encoded.length === 0 || encoded.length > Math.ceil(maxImageBytes / 3) * 4 ||
    encoded.length % 4 !== 0 || !/^[A-Za-z0-9+/]+={0,2}$/.test(encoded)
  ) return false;
  let binary: string;
  try {
    binary = atob(encoded);
  } catch {
    return false;
  }
  if (
    binary.length > maxImageBytes || binary.length < 16 ||
    binary.charCodeAt(0) !== 0xff || binary.charCodeAt(1) !== 0xd8 ||
    binary.charCodeAt(binary.length - 2) !== 0xff ||
    binary.charCodeAt(binary.length - 1) !== 0xd9
  ) return false;

  let offset = 2;
  let hasFrame = false;
  while (offset + 4 < binary.length) {
    if (binary.charCodeAt(offset++) !== 0xff) return false;
    while (binary.charCodeAt(offset) === 0xff) offset++;
    const marker = binary.charCodeAt(offset++);
    const length = (binary.charCodeAt(offset) << 8) |
      binary.charCodeAt(offset + 1);
    if (length < 2 || offset + length > binary.length - 2) return false;
    if (
      [
        0xc0,
        0xc1,
        0xc2,
        0xc3,
        0xc5,
        0xc6,
        0xc7,
        0xc9,
        0xca,
        0xcb,
        0xcd,
        0xce,
        0xcf,
      ].includes(marker)
    ) {
      if (
        length < 8 ||
        ((binary.charCodeAt(offset + 3) << 8) |
            binary.charCodeAt(offset + 4)) === 0 ||
        ((binary.charCodeAt(offset + 5) << 8) |
            binary.charCodeAt(offset + 6)) === 0
      ) return false;
      hasFrame = true;
    }
    if (marker === 0xda) return hasFrame && offset + length < binary.length - 2;
    offset += length;
  }
  return false;
}
