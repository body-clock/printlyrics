# LRCLIB also matches albums. Only title and artist count as evidence here.
class SongQuery::Match
  Words = SongQuery::Words

  attr_reader :result

  def initialize(query, result)
    @query = query
    @result = result
    @title = Words.tokenize(result.title)
    @title_words = Words.fold_all(@title)
    @artist_words = Words.fold_all(Words.tokenize(result.artist))
    @terms = @title_words + @artist_words
    @words = query.significant_tokens
    @typed = query.folded_tokens
  end

  def accepted? = rejection_reason.nil?

  def rejection_reason
    return :insufficient_terms if @words.empty? && @query.tokens.size < 2
    # "Is This It", "9 to 5" and "Your Song" need an ordered title match.
    return (:ordered_title unless ordered_title?) if @words.all? { |word| common?(word) }

    coverage_rejection
  end

  def score
    [ -coverage, extra_title_words, -artist_words ]
  end

  private

  def common?(word) = Words.single_digit?(word) || Words.noise?(word)

  # The source may file "Song for You" as "A Song for You".
  def ordered_title?
    @title == @query.tokens || (@words.any? && @title.drop(1) == @query.tokens && %w[a an the].include?(@title.first))
  end

  def coverage_rejection
    threshold = @words.size >= 4 ? @words.size - 1 : @words.size
    return if coverage >= threshold
    return :required_term if @required_term_missing
    return :no_overlap if coverage.zero?
    return :short_typo if short_typo?

    coverage == threshold - 1 ? :one_term_short : :partial_overlap
  end

  def short_typo?
    @single_missing_word && @terms.any? { |word| Words.short_typo?(@single_missing_word, word) }
  end

  def coverage
    @coverage ||= count_matches
  end

  def count_matches
    title = SongQuery::TitleMatch.new(@query, title: @title_words, artist: @artist_words)
    return @words.size if title.compound_title?

    missing = missing_words
    return @words.size if missing.empty? || title.alternate_spelling?

    partial_coverage(missing)
  end

  def missing_words
    @words.reject do |token|
      word = Words.fold(token)
      split_title_words.include?(word) || @terms.any? { |candidate| Words.same_word?(word, candidate) }
    end
  end

  # Both halves of "home sick" in a record titled "Homesick".
  def split_title_words
    @split_title_words ||= @typed.each_cons(2).select { |pair| @title_words.include?(pair.join) }.flatten
  end

  def partial_coverage(missing)
    @required_term_missing = missing.any? { |token| must_match?(token) }
    return 0 if @required_term_missing
    @single_missing_word = Words.fold(missing.first) if missing.one?

    # Only give a distant spelling ("Cruise" for "Cruz") credit when
    # two other words support it. "Videophone" alone cannot match "Video".
    matches = @words.size - missing.size
    matches >= 2 && variant_match?(missing) ? matches + 1 : matches
  end

  def variant_match?(missing)
    missing.any? { |token| @terms.any? { |word| Words.variant?(Words.fold(token), word) } }
  end

  def must_match?(token)
    return true if @query.corrections[token]&.include?(" ")
    return true if token.match?(/\A\d+\z/)

    Words::NUMBER_WORDS.key?(token) && @terms.any? { |word| word.match?(/\A\d+\z/) }
  end

  def extra_title_words
    @title_words.count do |word|
      @typed.none? { |token| Words.same_word?(word, token) || Words.variant?(word, token) }
    end
  end

  def artist_words
    @words.count do |token|
      @artist_words.any? { |word| Words.same_word?(Words.fold(token), word) }
    end
  end
end
