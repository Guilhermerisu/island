.pragma library

// Whether a file is a picture (by its name), shown as one; anything else
// (a PDF, a document) shows as a file's card.
function isPicture(path) {
  return /\.(png|jpe?g|webp|gif|heic|heif)$/i.test(String(path || ""))
}
