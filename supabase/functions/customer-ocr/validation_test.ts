import { isValidImageRequest, readBoundedBody } from "./validation.ts";

function assert(value: boolean) {
  if (!value) throw new Error("Assertion failed");
}

Deno.test("accepts a structurally plausible JPEG and rejects invalid input", () => {
  const jpeg = new Uint8Array([
    0xff,
    0xd8,
    0xff,
    0xc0,
    0x00,
    0x08,
    0x08,
    0x00,
    0x01,
    0x00,
    0x01,
    0x01,
    0xff,
    0xda,
    0x00,
    0x02,
    0x00,
    0xff,
    0xd9,
  ]);
  const encoded = btoa(String.fromCharCode(...jpeg));
  assert(isValidImageRequest({ image_base64: encoded }));
  assert(!isValidImageRequest({ image_base64: btoa("not an image") }));
  assert(!isValidImageRequest({ image_base64: encoded, extra: true }));
  assert(!isValidImageRequest({ image_base64: "abcd===" }));
  assert(
    !isValidImageRequest({ image_base64: "A".repeat(8 * 1024 * 1024 + 4) }),
  );
});

Deno.test("bounds streamed body even without content-length", async () => {
  const request = new Request("https://example.test", {
    method: "POST",
    body: new ReadableStream({
      start(controller) {
        controller.enqueue(
          new TextEncoder().encode('{"image_base64":"too long"}'),
        );
        controller.close();
      },
    }),
  });
  let rejected = false;
  try {
    await readBoundedBody(request, 5, new AbortController().signal);
  } catch (error) {
    rejected = error instanceof RangeError;
  }
  assert(rejected);
});
