# Yield precise requests first so an ordinary hit never loads the vocabulary.
class SongQuery::Attempts
  def initialize(query)
    @query = query
    @words = query.significant_tokens
  end

  def each
    return enum_for(:each) unless block_given?
    return if @query.blank?

    seen = Set.new
    requests do |attempt|
      next unless seen.add?(attempt)

      yield attempt
      break if seen.size == SongQuery::ATTEMPT_LIMIT
    end
  end

  private

  def requests(&block)
    yield fields(*@query.field_parts) if @query.confident_split?
    yield keywords(@query.cleaned)
    alternate_spellings(&block)
    field_requests(&block)
    partial_requests(&block)
    individual_terms(&block)
  end

  def alternate_spellings
    spellings = [ @query.spaced_words, numbered_tokens, @words ]
    spellings.unshift(@query.corrected_words) if @query.corrections.any?
    # A repeat of an earlier request is skipped.
    spellings.each { |words| yield keywords(words.join(" ")) if words.present? }
  end

  def numbered_tokens
    @query.tokens.map { |token| SongQuery::Words::NUMBER_WORDS.fetch(token, token) }
  end

  def field_requests
    return unless @query.field_parts && !@query.confident_split?

    yield fields(*@query.field_parts)
    yield fields(*@query.field_parts.reverse) unless @query.field_separator == "by"
  end

  def partial_requests(&block)
    joined_words(&block)
    # For a long title and artist, keep as much context as possible before
    # asking for individual words. Try the last two and first two omissions.
    if @words.size > 4
      [ -1, -2, 0, 1 ].each { |i| yield without(i) }
    end
  end

  # Two words may be one in the title: "Margarita Ville", "Home Sick Dayseeker".
  def joined_words
    first, second, third = @words
    yield keywords("#{first}#{second}") if @words.size == 2
    return unless @words.size == 3

    yield keywords("#{first}#{second} #{third}")
    yield keywords("#{first} #{second}#{third}")
  end

  def individual_terms(&block)
    longest = longest_words
    yield keywords(longest.first) if longest.any?
    word_pairs(&block)
    @words.each_index { |i| yield without(i) } if (3..4).cover?(@words.size)
    longest.each { |word| yield keywords(word) }
  end

  def word_pairs
    @words.each_cons(2).first(4).each { |pair| yield keywords(pair.join(" ")) }
  end

  def longest_words
    @words.sort_by { |word| [ -SongQuery::Words.fold(word).length, word ] }.first(4)
  end

  def without(index)
    words = @words.dup
    words.delete_at(index)
    keywords(words.join(" "))
  end

  def keywords(text)
    SongQuery::Attempt.new(:keywords, { q: text })
  end

  def fields(title, artist)
    SongQuery::Attempt.new(:fields, { track_name: title, artist_name: artist })
  end
end
