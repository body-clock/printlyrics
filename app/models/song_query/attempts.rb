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

  def requests
    yield fields(*@query.field_parts) if confident_split?
    yield keywords(@query.cleaned)
    yield keywords(@query.corrected_words.join(" ")) if @query.corrections.any?
    numbered = @query.tokens.map { |token| SongQuery::Words::NUMBER_WORDS.fetch(token, token) }
    yield keywords(numbered.join(" ")) if numbered != @query.tokens
    yield keywords(@words.join(" ")) if @words.any?

    if @query.field_parts && !confident_split?
      yield fields(*@query.field_parts)
      yield fields(*@query.field_parts.reverse) unless @query.field_separator == "by"
    end

    yield keywords(@words.join) if (2..3).cover?(@words.size)
    # For a long title and artist, keep as much context as possible before
    # asking for individual words. Try the last two and first two omissions.
    if @words.size > 4
      [ -1, -2, 0, 1 ].each { |i| yield without(i) }
    end

    longest = @words.sort_by { |word| [ -SongQuery::Words.fold(word).length, word ] }.first(4)
    yield keywords(longest.first) if longest.any?
    @words.each_cons(2).first(4).each { |pair| yield keywords(pair.join(" ")) }
    @words.each_index { |i| yield without(i) } if (3..4).cover?(@words.size)
    longest.each { |word| yield keywords(word) }
  end

  # "Stand by Me" is more likely a title than a title and performer.
  def confident_split?
    @query.field_separator == "by" && @query.field_parts.all? { |part| part.split.size >= 2 }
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
