# Only source metadata verified when a sheet was generated can suggest a
# spelling. Keep words together by song so a correction has to fit the
# surrounding query, even when the visitor mistyped several words.
class SongQuery::Vocabulary
  Words = SongQuery::Words
  SONG_LIMIT = 20_000

  COLUMNS = %i[title artist source_id album duration_seconds print_page_count].freeze

  # Compared by identity, so songs can be intersected without hashing their terms.
  class Entry
    attr_reader :terms

    def initialize(song, terms)
      @song = song
      @terms = terms
    end

    def title = @song[0]
    def print_count = @song[5].to_i

    def result
      title, artist, id, album, duration = @song
      LrcLibResult.new(id:, title:, artist:, album: album.to_s, duration: duration.to_f,
        plain_lyrics: nil, synced_lyrics: nil, instrumental: false)
    end
  end

  # This process shares one read-only index. Serializing and copying it
  # for every miss would cost more than looking up the words.
  CACHE = ActiveSupport::Cache::MemoryStore.new(coder: nil)

  def self.current
    CACHE.fetch("verified_songs", expires_in: 10.minutes, race_condition_ttl: 10.seconds) do
      songs = Song.where.not(last_verified_at: nil).order(last_verified_at: :desc, id: :desc).limit(SONG_LIMIT)
      new(songs.pluck(*COLUMNS).uniq { |title, artist| [ title, artist ] })
    end
  end

  def initialize(songs)
    @index = {}
    songs.each { |song| index_song(song) }
    @index.each_value(&:freeze)
    @index.freeze
  end

  def corrections(tokens)
    words = tokens.uniq.select { |token| Words.significant?(token) }
    # A typo can itself be a rare word in an unrelated song. Try the next
    # exact term if no song under that spelling supports the whole query.
    anchors = words.filter_map { |token| @index[Words.fold(token)] }
    seen = Set.new.compare_by_identity
    anchors.sort_by(&:size).each do |candidates|
      best = best_correction(words, candidates, seen)
      return best if best
    end
    {}
  end

  def entries(word) = @index.fetch(word, [])

  # Indexed words that begin or end like this one. A typo rarely reaches both
  # ends, and comparing the whole index would be too slow for a waiting visitor.
  def lookalikes(word) = beginning_with(word) | endings.fetch(word.last(2), [])
  def beginning_with(word) = beginnings.fetch(word.first(2), [])

  private

  def beginnings = @beginnings ||= spellable.group_by { |word| word.first(2) }
  def endings = @endings ||= spellable.group_by { |word| word.last(2) }

  # "10" and "11" are different numbers, not spellings of each other.
  def spellable = @index.keys.reject { |word| word.size < 3 || word.match?(/\d/) }

  def index_song(song)
    entry = Entry.new(song, spellings(song[0]).merge(spellings(song[1])).freeze)
    entry.terms.each_key { |word| (@index[word] ||= []) << entry }
  end

  def best_correction(words, candidates, seen)
    candidates.lazy.filter_map do |entry|
      next unless seen.add?(entry)

      changes = replacements(words, entry.terms)
      return changes if changes&.empty?

      changes
    end.min_by(&:size)
  end

  # Never form a compound across the boundary between title and performer.
  def spellings(text)
    tokens = Words.tokenize(text)
    (1..3).each_with_object({}) do |size, terms|
      tokens.each_cons(size) do |part|
        key = Words.fold(part.join)
        terms[key] ||= size == 1 ? key : part.join(" ")
      end
    end
  end

  def replacements(words, terms)
    words.each_with_object({}) do |token, changes|
      word = Words.fold(token)
      replacement = terms[word] || nearest(word, terms)
      return unless replacement

      changes[token] = replacement unless replacement == word || replacement == token
    end
  end

  def nearest(word, terms)
    return if word.size < Words::TYPO_LENGTH || word.match?(/\d/)

    terms.each do |candidate, spelling|
      next if candidate.match?(/\d/)
      return spelling if Words.same_word?(word, candidate)
      return spelling if repeated_letter?(word, candidate)
    end
    nil
  end

  def repeated_letter?(word, candidate)
    word.size == candidate.size + 1 && word.squeeze == candidate
  end
end
