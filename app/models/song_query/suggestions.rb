# Songs verified here whose title and artist account for every word of a
# misspelled query. LRCLIB needs exact words, so a one-word typo gets nothing
# back to compare with. These are guesses to offer, never answers.
class SongQuery::Suggestions
  Words = SongQuery::Words

  LIMIT = 3
  # Long pasted sentences are not misspelled titles.
  WORD_LIMIT = 8
  # Shorter words are one edit from too many others to stand on their own.
  SOLID_LENGTH = 5
  LOOSE_EDITS = 2
  PREFIX_LENGTH = 3

  # `loose` marks a guess that needs an exact word beside it.
  Fit = Data.define(:term, :cost, :loose)
  Suggestion = Data.define(:entry, :fits) do
    def cost = fits.sum(&:cost)
    def score = [ cost, extra_title_words, -entry.print_count ]
    def plausible? = supported? && (title_words & covered_words).any? && extra_title_words <= 1

    private

    def supported?
      loose = fits.count(&:loose)
      loose.zero? || (loose == 1 && fits.any? { |fit| fit.cost.zero? })
    end

    def title_words
      Words.tokenize(entry.title).select { |word| Words.significant?(word) }.map { |word| Words.fold(word) }.uniq
    end

    def covered_words
      fits.flat_map { |fit| entry.terms.fetch(fit.term).split }.map { |word| Words.fold(word) }
    end

    def extra_title_words = (title_words - covered_words).size
  end

  def initialize(query, vocabulary)
    @words = query.folded_tokens
    @vocabulary = vocabulary
    @fits = {}
  end

  def results
    return [] if @words.size > WORD_LIMIT

    phrasings.flat_map { |words| suggestions(words) }
      .sort_by(&:score).map { |suggestion| suggestion.entry.result }
      .uniq(&:recording_key).first(LIMIT)
  end

  private

  # As typed, then with each neighboring pair joined: "Un Till I Found You".
  def phrasings
    joined = (0...@words.size - 1).map { |i| [ *@words[0...i], @words[i, 2].join, *@words[(i + 2)..] ] }
    [ @words, *joined ].map { |words| words.select { |word| Words.significant?(word) } }.uniq.reject(&:empty?)
  end

  def suggestions(words)
    songs = words.map.with_index(1) { |word, position| songs_fitting(word, last: position == words.size) }
    songs.map(&:keys).reduce(:&)
      .map { |entry| Suggestion.new(entry:, fits: songs.map { |fits| fits.fetch(entry) }) }
      .select(&:plausible?)
  end

  def songs_fitting(word, last:)
    @fits[[ word, last ]] ||= fits(word, last:).sort_by(&:cost).each_with_object({}) do |fit, songs|
      @vocabulary.entries(fit.term).each { |entry| songs[entry] ||= fit }
    end
  end

  def fits(word, last:)
    exact = Fit.new(term: word, cost: 0, loose: false)
    return [ exact ] if word.size < 3 || word.match?(/\d/)

    [ exact, *misspellings(word), *(completions(word) if last) ]
  end

  def misspellings(word)
    short = word.size < SOLID_LENGTH
    @vocabulary.lookalikes(word).filter_map do |term|
      cost = SongQuery::EditDistance.within(short ? 1 : LOOSE_EDITS, word, term)
      Fit.new(term:, cost:, loose: short || cost > 1) if cost&.positive?
    end
  end

  # The visitor may have stopped partway through the last word.
  def completions(word)
    return [] if word.size < PREFIX_LENGTH

    @vocabulary.beginning_with(word).select { |term| term.size > word.size && term.start_with?(word) }
      .map { |term| Fit.new(term:, cost: 1, loose: true) }
  end
end
