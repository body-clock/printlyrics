class SongbookEntry < ApplicationRecord
  # Best fit is a preference. The browser measures the actual column count.
  SIZES = %w[s m l xl].freeze
  COLUMNS = [ 1, 2 ].freeze
  BEST_FIT = "auto"
  COLUMN_MODES = {
    "1" => { columns: 1, best_fit: false },
    "2" => { columns: 2, best_fit: false },
    BEST_FIT => { best_fit: true }
  }.freeze
  DEFAULT_SIZE = "m"
  DEFAULT_COLUMNS = 1

  belongs_to :songbook
  belongs_to :lyric

  validates :size, inclusion: { in: SIZES }
  validates :columns, inclusion: { in: COLUMNS }

  def column_mode
    best_fit? ? BEST_FIT : columns.to_s
  end
end
