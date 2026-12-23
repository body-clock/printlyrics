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
    yield keywords(@query.corrected_words.join(" ")) if @query.corrections.any?
    numbered = numbered_tokens
    yield keywords(numbered.join(" ")) if numbered != @query.tokens
    yield keywords(@words.join(" ")) if @words.any?
  end

  def numbered_tokens
    @query.tokens.map { |token| SongQuery::Words::NUMBER_WORDS.fetch(token, token) }
  end

  def field_requests
    return unless @query.field_parts && !@query.confident_split?

    yield fields(*@query.field_parts)
    yield fields(*@query.field_parts.reverse) unless @query.field_separator == "by"
  end

  def partial_requests
    yield keywords(@words.join) if (2..3).cover?(@words.size)
    # For a long title and artist, keep as much context as possible before
    # asking for individual words. Try the last two and first two omissions.
    if @words.size > 4
      [ -1, -2, 0, 1 ].each { |i| yield without(i) }
    end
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
