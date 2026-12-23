# Only source metadata verified when a sheet was generated can suggest a
# spelling. Keep words together by song so a correction has to fit the
# surrounding query, even when the visitor mistyped several words.
class SongQuery::Vocabulary
  Words = SongQuery::Words
  SONG_LIMIT = 20_000

  # This process shares one read-only index. Serializing and copying it
  # for every miss would cost more than looking up the words.
  CACHE = ActiveSupport::Cache::MemoryStore.new(coder: nil)

  def self.current
    CACHE.fetch("verified_songs", expires_in: 10.minutes, race_condition_ttl: 10.seconds) do
      songs = Song.where.not(last_verified_at: nil).order(last_verified_at: :desc, id: :desc).limit(SONG_LIMIT)
      new(songs.pluck(:title, :artist).uniq)
    end
  end

  def initialize(songs)
    @index = {}
    songs.each { |title, artist| index_song(title, artist) }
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

  private

  def index_song(title, artist)
    terms = spellings(title).merge(spellings(artist)).freeze
    terms.each_key { |word| (@index[word] ||= []) << terms }
  end

  def best_correction(words, candidates, seen)
    candidates.lazy.filter_map do |terms|
      next unless seen.add?(terms)

      changes = replacements(words, terms)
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
