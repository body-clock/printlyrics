# A list of songs a visitor pasted, and what became of each line.
#
# It outlives the book it starts. A free book takes the first songs, and the
# rest wait here with their lyrics already loaded, so an upgrade can deliver
# them from the database even when the buyer has closed the tab.
class Setlist < ApplicationRecord
  UNBUILT_RETENTION = 30.days

  belongs_to :songbook, optional: true
  has_many :songs, -> { order(:position) },
    class_name: "SetlistSong", dependent: :destroy, inverse_of: :setlist

  before_validation(on: :create) { self.token ||= SecureRandom.urlsafe_base64(12) }
  validates :token, presence: true, uniqueness: true

  def self.enabled? = Rails.configuration.x.setlists_enabled == true

  # A list that became a book is removed with that book by its foreign key.
  def self.purge_unbuilt!
    where(songbook_id: nil, created_at: ..UNBUILT_RETENTION.ago).delete_all
  end

  def to_param = token

  # The book may already exist: a second click, or a song fixed after the book
  # was made. Either way the waiting songs fill whatever room it has.
  def fill_book!
    with_lock do
      next songbook if songs.waiting.none?

      update!(songbook: Songbook.create!) unless songbook
      place_waiting_songs
      songbook
    end
  end

  def waiting_count = songs.waiting.count
  def found_count = songs.found.count
  def pending? = songs.pending.exists?

  # Ranges rather than counts, so a report cannot describe one person's list.
  def analytics_properties
    total, found = songs.count, found_count
    size = { 10 => "2-10", 25 => "11-25", 50 => "26-50" }.find { |limit, _| total <= limit }&.last || "51-100"
    share = if found == total then "all"
    elsif found.zero? then "none"
    else found * 4 >= total * 3 ? "most" : "some"
    end
    { setlist_size: size, setlist_found: share }
  end

  private

  def place_waiting_songs
    songs.waiting.each do |song|
      break if songbook.full?

      song.place!(songbook)
    end
  end
end
