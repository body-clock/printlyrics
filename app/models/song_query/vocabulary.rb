# Only source metadata verified when a sheet was generated can suggest a
# spelling. Keep words together by song so a correction has to fit the
# surrounding query, even when the visitor mistyped several words.
class SongQuery::Vocabulary
  Words = SongQuery::Words
  SONG_LIMIT = 5_000
  CANDIDATE_LIMIT = 50

  # This process shares one read-only index. Serializing and copying it
  # for every miss would cost more than looking up the words.
  CACHE = ActiveSupport::Cache::MemoryStore.new(coder: nil)

  def self.current
    CACHE.fetch("verified_songs", expires_in: 10.minutes, race_condition_ttl: 10.seconds) do
      new(Song.where.not(last_verified_at: nil).order(id: :desc).limit(SONG_LIMIT).pluck(:title, :artist))
    end
  end

  def initialize(songs)
    @index = {}
    songs.each do |title, artist|
      terms = spellings(title).merge(spellings(artist)).freeze
      terms.each_key do |word|
        entries = @index[word] ||= []
        entries << terms if entries.size < CANDIDATE_LIMIT
      end
    end
    @index.each_value(&:freeze)
    @index.freeze
  end

  def corrections(tokens)
    words = tokens.uniq.select { |token| Words.significant?(token) }
    # Start with the most distinctive exact term. A lone joined title can
    # find its own split, but a typo needs another word as evidence.
    anchors = words.filter_map { |token| @index[Words.fold(token)] }
    candidates = anchors.min_by(&:size) || []
    options = candidates.filter_map { |terms| replacements(words, terms) }
    options.min_by(&:size) || {}
  end

  private

  # Never form a compound across the boundary between title and performer.
  def spellings(text)
    tokens = Words.tokenize(text)
    terms = {}
    (1..3).each do |size|
      tokens.each_cons(size) do |part|
        key = Words.fold(part.join)
        terms[key] ||= size == 1 ? key : part.join(" ")
      end
    end
    terms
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
      return spelling if word.size == candidate.size + 1 && word.squeeze == candidate
    end
    nil
  end
end
