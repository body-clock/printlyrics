export async function updateSongbook(url, changes) {
  const token = document.querySelector("meta[name='csrf-token']")?.content
  const response = await fetch(url, {
    method: "PATCH",
    credentials: "same-origin",
    headers: {
      "Content-Type": "application/json",
      "Accept": "application/json",
      ...(token && { "X-CSRF-Token": token })
    },
    body: JSON.stringify(changes)
  })

  if (!response.ok || response.redirected) throw new Error(`Songbook update failed (${response.status})`)
}
