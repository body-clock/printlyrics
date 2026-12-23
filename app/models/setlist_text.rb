# The visitor's pasted text, read as one song per line.
class SetlistText
  include ActiveModel::Model
  include ActiveModel::Attributes

  MINIMUM = Songbook::SET_SIZE
  MAXIMUM = Songbook::UPGRADED_LIMIT
  MAX_CHARACTERS = 30_000

  # "1. Song", "2) Song" and bullets. A bare number stays, because "7 Years"
  # and "99 Problems" start with one.
  LIST_MARKER = /\A(?:\d{1,3}[.)]\s+|[-*•–—]\s+)/
  HEADING = /:\z/

  attribute :list, :string

  validate :song_count_supported

  def self.model_name = ActiveModel::Name.new(self, nil, "Setlist")

  def songs
    @songs ||= list.to_s.lines.filter_map { |line| read(line) }.uniq(&:downcase)
  end

  def save
    return false unless valid?

    Setlist.transaction do
      Setlist.create!.tap do |setlist|
        songs.each.with_index(1) { |query, position| setlist.songs.create!(query:, position:) }
      end
    end
  end

  private

  # Spreadsheet rows arrive with tabs, often behind a row number.
  def read(line)
    cells = line.split("\t").map(&:squish).reject(&:empty?)
    cells.shift if cells.many? && cells.first.match?(/\A\d+[.)]?\z/)
    song = cells.first(2).join(" - ").sub(LIST_MARKER, "").strip
    song.first(200) unless song.empty? || song.match?(HEADING)
  end

  def song_count_supported
    if list.to_s.length > MAX_CHARACTERS || songs.size > MAXIMUM
      errors.add(:list, :too_many, maximum: MAXIMUM)
    elsif songs.size < MINIMUM
      errors.add(:list, :too_few, minimum: MINIMUM)
    end
  end
end
