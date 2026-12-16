// Lay out the contents first. Each number has a reserved column, so filling
// it in as songs paginate cannot change how many contents pages precede them.
export function renderSongbook(pages, heading, songs, renderSong) {
  let list
  const references = songs.map((song) => {
    if (!list) list = appendContentsPage(pages, heading)
    const row = document.createElement("li")
    const label = document.createElement("span")
    label.textContent = song.title
    if (song.artist) {
      const artist = document.createElement("em")
      artist.textContent = song.artist
      label.append(" ", artist)
    }
    const leader = document.createElement("span")
    leader.className = "contents-leader"
    const reference = document.createElement("span")
    reference.className = "contents-reference"
    row.append(label, leader, reference)
    list.append(row)
    if (list.scrollHeight > list.clientHeight && list.childElementCount > 1) {
      list = appendContentsPage(pages, heading)
      list.append(row)
    }
    return reference
  })

  songs.forEach((song, index) => {
    references[index].textContent = pages.childElementCount + 1
    renderSong(song)
  })

  Array.from(pages.children).forEach((page, index) => {
    const number = page.querySelector(".songbook-page-number") || document.createElement("span")
    number.className = "songbook-page-number"
    number.setAttribute("aria-hidden", "true")
    number.textContent = index + 1
    page.append(number)
  })
}

function appendContentsPage(pages, heading) {
  const page = document.createElement("article")
  page.className = "paper size-m songbook-contents"
  page.dataset.previewPage = ""
  const header = document.createElement("header")
  header.className = "lyric-header"
  const title = document.createElement("h1")
  title.textContent = heading
  header.append(title)
  const list = document.createElement("ol")
  page.append(header, list)
  pages.append(page)
  return list
}
