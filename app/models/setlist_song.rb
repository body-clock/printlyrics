# One line of a pasted setlist, from the visitor's wording to a place in a book.
class SetlistSong < ApplicationRecord
  FOUND = %w[matched check pasted].freeze
  STATUSES = [ "pending", *FOUND, "missing" ].freeze
  LYRICS_LIMIT = 50_000

  belongs_to :setlist, inverse_of: :songs

  validates :query, presence: true, length: { maximum: 200 }
  validates :status, inclusion: { in: STATUSES }

  scope :pending, -> { where(status: "pending") }
  scope :found, -> { where(status: FOUND) }
  scope :waiting, -> { found.where(skipped: false, placed_at: nil) }

  STATUSES.each { |name| define_method(:"#{name}?") { status == name } }

  def found? = FOUND.include?(status)
  def placed? = placed_at.present?

  # Searches for the line and loads the lyrics of the best answer, so a song
  # counted as found is one that can be printed. Returns the search. An outage
  # raises and leaves the line pending.
  def find_match!(client:)
    return unless pending?

    search = SongSearch.new(query:)
    search.perform(client:, limit: SetlistMatch::POOL)
    apply_match!(SetlistMatch.new(query, search.results), client)
    search
  end

  # Only a record the search offered can be chosen, so a request cannot fetch
  # an arbitrary one.
  def choose!(id, client:)
    raise ActiveRecord::RecordNotFound unless candidates.any? { |row| row["id"].to_s == id.to_s }

    result = client.find(id)
    raise LrcLibClient::NotFoundError unless result.printable?

    settle!(result, status: "matched")
  end

  def reword!(wording)
    change!(query: wording.squish.first(200), status: "pending", skipped: false, candidates: [], **blank_source)
  end

  def paste!(text)
    change!(**blank_source, status: "pasted", skipped: false, title: query, lyrics: text.first(LYRICS_LIMIT))
  end

  def skip!(value) = change!(skipped: value)

  # The page keeps its own copy, so the list lets go of the lyrics.
  def place!(songbook)
    creation = LyricPageCreation.new(attributes: { title:, artist:, lyrics: }, metadata: source_metadata)
    return false unless creation.save

    songbook.append!(creation.lyric)
    update!(placed_at: Time.current, lyrics: nil, candidates: [])
  end

  private

  def apply_match!(match, client)
    rows = match.candidates
    result = first_printable(rows, client)
    return change!(status: "missing", candidates: []) unless result

    settle!(result, status: match.certain?(result) ? "matched" : "check",
      candidates: rows.map { |row| { id: row.id, title: row.title, artist: row.artist } })
  end

  def first_printable(rows, client)
    rows.each do |row|
      result = client.find(row.id)
      return result if result.printable?
    rescue LrcLibClient::NotFoundError
      next
    end
    nil
  end

  def settle!(result, **changes)
    change!(source_id: result.id, title: result.title.first(200), artist: result.artist.first(200),
      album: result.album.to_s.first(300).presence, duration_seconds: result.duration.round,
      lyrics: result.lyrics, skipped: false, **changes)
  end

  # A line already in the book is that book's to edit.
  def change!(**attributes)
    with_lock { placed? ? false : update!(attributes) }
  end

  def blank_source
    { source_id: nil, title: nil, artist: nil, album: nil, duration_seconds: nil, lyrics: nil }
  end

  def source_metadata
    { source_id:, title:, artist:, album:, duration_seconds: } if source_id
  end
end
