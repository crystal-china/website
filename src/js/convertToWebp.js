const WEBP_QUALITY = 0.85;
const CONVERTIBLE_TYPES = ["image/png", "image/jpeg", "image/bmp", "image/x-ms-bmp"];

export default async function convertToWebp(file) {
    if (!CONVERTIBLE_TYPES.includes(file.type)) return file;

    let image;
    try {
        if (file.type === "image/png" && await isAnimatedPng(file)) return file;

        image = await createImageBitmap(file);
        const canvas = document.createElement("canvas");
        canvas.width = image.width;
        canvas.height = image.height;
        const context = canvas.getContext("2d");
        if (!context) return file;

        context.drawImage(image, 0, 0);
        const blob = await new Promise((resolve) => {
            canvas.toBlob(resolve, "image/webp", WEBP_QUALITY);
        });

        if (!blob || blob.type !== "image/webp" || blob.size === 0 || blob.size >= file.size) {
            return file;
        }

        const name = file.name.replace(/\.[^.]*$/, "") || "image";
        return new File([blob], `${name}.webp`, { type: "image/webp" });
    } catch {
        return file;
    } finally {
        image?.close();
    }
}

async function isAnimatedPng(file) {
    const data = new DataView(await file.arrayBuffer());
    // APNG declares its animation in an acTL chunk before the first IDAT.
    for (let offset = 8; offset + 12 <= data.byteLength;) {
        const type = data.getUint32(offset + 4);
        if (type === 0x6163544c) return true;
        if (type === 0x49444154) return false;
        offset += data.getUint32(offset) + 12;
    }
    return false;
}
