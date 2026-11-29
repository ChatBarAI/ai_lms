// Status messages for the AI tutors, coloured like the app's notices. The element carries
// the box shape (rounded border, padding) in its markup; this sets the text and colour.
export const MESSAGE_TONE_CLASSES = {
  info: ["bg-gray-50", "border-gray-200", "text-gray-700"],
  success: ["bg-green-50", "border-green-200", "text-green-800"],
  warning: ["bg-amber-50", "border-amber-200", "text-amber-800"],
  error: ["bg-red-50", "border-red-200", "text-red-800"]
}

// tone: "info", "success", "warning" or "error". An empty text hides the box.
export function showMessage(element, text, tone = "info") {
  element.textContent = text || ""
  element.classList.toggle("hidden", !text)
  Object.entries(MESSAGE_TONE_CLASSES).forEach(([name, classes]) => {
    classes.forEach((klass) => element.classList.toggle(klass, name === tone))
  })
}
