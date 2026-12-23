class Songbook < ApplicationRecord
  include Retained

  # A songbook only becomes a set once it holds more than one song. The row is
  # created by a click, so a one-song songbook is a draft rather than a set, and
  # this is the threshold the creation event reports.
  SET_SIZE = 2

  # Existing books keep their original allowance, including one-song drafts.
  # Only new books use the smaller limit when an upgrade is available.
  MAX_SONGS = 25
  FREE_LIMIT = 10
  UPGRADED_LIMIT = 100

  attribute :free_song_limit, :integer, default: -> { Songbook.new_book_limit }

  class LimitReached < StandardError; end

  has_many :entries, -> { order(:position) },
    class_name: "SongbookEntry", dependent: :destroy, inverse_of: :songbook
  has_many :lyrics, through: :entries
  has_one :setlist, dependent: :destroy

  def self.new_book_limit = SongbookCheckout.enabled? ? FREE_LIMIT : MAX_SONGS

  def upgraded? = upgraded_at.present?
  def song_limit = upgraded? ? UPGRADED_LIMIT : free_song_limit
  def full? = entries.size >= song_limit

  # The checkout return and a payment notification can arrive together. Only
  # the first grants the upgrade and keeps the book and every current sheet.
  def upgrade!
    with_lock do
      next false if upgraded?

      self.upgraded_at = Time.current
      preserve!
      true
    end
  end

  # A set starts from the sheets the visitor already made, in the order they
  # made them, so the first song is the one that carried them here.
  def self.start_with(*lyrics, layout: nil)
    transaction do
      songbook = create!
      lyrics.flatten.each { |lyric| songbook.append!(lyric, layout: layout) }
      songbook
    end
  end

  # A songbook is only as usable as the songs inside it, so a visit renews every
  # member page instead of the set alone.
  def self.renew_retention!(token)
    songbook = super
    return songbook if songbook.expires_at.nil?

    Lyric.where(id: songbook.entries.select(:lyric_id))
      .where.not(expires_at: nil)
      .update_all(expires_at: RETENTION_PERIOD.from_now)
    songbook
  end

  # A kept songbook keeps the songs inside it, including songs added later.
  def preserve!
    transaction do
      update!(expires_at: nil)
      Lyric.where(id: entries.select(:lyric_id)).update_all(expires_at: nil)
    end
  end

  def append!(lyric, layout: nil)
    # Two tabs adding a song at the same time would otherwise choose the same
    # next position.
    with_lock do
      raise LimitReached if full?

      # The sheet that starts a set carries the format it was viewed in. Later
      # songs join the format the set is already using, so formatting one song
      # and adding another does not send the visitor back to the defaults.
      previous = entries.reorder(position: :desc).first
      layout ||= {
        size: previous&.size || SongbookEntry::DEFAULT_SIZE,
        columns: previous&.columns || SongbookEntry::DEFAULT_COLUMNS,
        best_fit: previous ? previous.best_fit? : true
      }
      entries.create!(
        lyric: lyric,
        position: (entries.maximum(:position) || 0) + 1,
        **layout
      )
      lyric.update_column(:expires_at, nil) if expires_at.nil?
    end
  end

  # Require the pair in the order the visitor saw. A stale tap must not
  # reverse someone else's move or swap with an unexpected neighbour.
  def swap_neighbors!(first_token, second_token)
    with_lock do
      first = entries.joins(:lyric).find_by(lyrics: { token: first_token })
      next false unless first

      second = entries.where(position: (first.position + 1)..).first
      next false unless second && second.lyric.token == second_token

      # Positions are unique within a book and start at one.
      position = first.position
      first.update!(position: 0)
      second_position = second.position
      second.update!(position:)
      first.update!(position: second_position)
    end
  end

  def remove!(lyric)
    transaction do
      removed = entries.find_by(lyric_id: lyric.id)&.destroy!
      next unless removed

      entries.reset
      # The passed object can predate a save or an upgrade in another tab.
      lyric.reload
      lyric.release! if lyric.expires_at.nil? && !SavedItem.keeps?(lyric)
      removed
    end
  end

  def a_set?
    entries.count >= SET_SIZE
  end
end
