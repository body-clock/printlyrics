export function setStanzaText(stanza, text) {
  // Keep the original newlines in textContent for pagination. Each block
  // restarts the hanging indent at a real lyric line, including after a wrap.
  const fragment = document.createDocumentFragment()
  text.split(/\r?\n/).forEach((line, index) => {
    if (index) fragment.append("\n")
    const span = document.createElement("span")
    span.className = "lyric-line"
    span.textContent = line
    fragment.append(span)
  })
  stanza.replaceChildren(fragment)
}

// Reuse the measured line nodes. Start a fresh section at each source stanza
// or column boundary, retaining the newlines inside each section.
export function fillColumn(column, lines, start, end) {
  let source, stanza
  for (let i = start; i < end; i++) {
    const line = lines[i]
    if (line.parentElement !== source) {
      source = line.parentElement
      stanza = source.cloneNode(false)
      column.append(stanza)
    } else {
      stanza.append("\n")
    }
    stanza.append(line)
  }
}

// Even in the fallback layout, keep a wrapped line together when it fits.
export function splitAtLyricLine(stanza) {
  if (stanza.childElementCount < 2) return

  const bottom = stanza.parentElement.getBoundingClientRect().bottom
  for (const line of stanza.children) {
    if (line.getBoundingClientRect().bottom <= bottom) continue
    if (line === stanza.firstElementChild) return

    const tail = document.createRange()
    tail.setStartBefore(line)
    tail.setEndAfter(stanza.lastElementChild)
    const continuation = stanza.cloneNode(false)
    continuation.append(tail.extractContents())
    stanza.lastChild.remove() // The newline before the first moved line.
    return continuation
  }
}
