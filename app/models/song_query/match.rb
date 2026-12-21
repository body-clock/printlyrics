# LRCLIB also matches albums. Only title and artist count as evidence here.
class SongQuery::Match
  Words = SongQuery::Words

  attr_reader :result

  def initialize(query, result)
    @query = query
    @result = result
    @title = Words.tokenize(result.title)
    @title_words = @title.map { |word| Words.fold(word) }
    @artist_words = Words.tokenize(result.artist).map { |word| Words.fold(word) }
    @terms = @title_words + @artist_words
    @words = query.significant_tokens
    @typed = query.tokens.map { |word| Words.fold(word) }
  end

  def accepted? = rejection_reason.nil?

  def rejection_reason
    return :insufficient_terms if @words.empty? && @query.tokens.size < 2
    # "Is This It" and "9 to 5" need an ordered title match.
    if @words.all? { |word| word.match?(/\A\d\z/) }
      return @title == @query.tokens ? nil : :ordered_title
    end

    threshold = @words.size >= 4 ? @words.size - 1 : @words.size
    return if coverage >= threshold
    return :required_term if @required_term_missing
    return :no_overlap if coverage.zero?
    if @single_missing_word && @terms.any? { |word| Words.short_typo?(@single_missing_word, word) }
      return :short_typo
    end

    coverage == threshold - 1 ? :one_term_short : :partial_overlap
  end

  def score
    [ -coverage, extra_title_words, -artist_words ]
  end

  private

  def coverage
    @coverage ||= count_matches
  end

  def count_matches
    return @words.size if compound_title?

    missing = @words.reject do |token|
      word = Words.fold(token)
      @terms.any? { |candidate| Words.same_word?(word, candidate) }
    end
    return @words.size if missing.empty? || short_title_typo? || accent_match? || corrected_title?
    @required_term_missing = missing.any? { |token| must_match?(token) }
    return 0 if @required_term_missing
    @single_missing_word = Words.fold(missing.first) if missing.one?

    # Only give a distant spelling ("Cruise" for "Cruz") credit when
    # two other words support it. "Videophone" alone cannot match "Video".
    matches = @words.size - missing.size
    if matches >= 2 && missing.any? { |token| @terms.any? { |word| Words.variant?(Words.fold(token), word) } }
      matches += 1
    end
    matches
  end

  # An accent can change a short word's meaning. Each field must contribute
  # a word the other lacks, and every significant word must match exactly
  # once accents are removed.
  def accent_match?
    return false if @words.size < 2
    return false if @words.all?(&:ascii_only?) && @terms.all?(&:ascii_only?)

    words = @words.map { |word| Words.without_accents(Words.fold(word)) }
    title = @title_words.map { |word| Words.without_accents(word) }
    artist = @artist_words.map { |word| Words.without_accents(word) }

    return false unless (words - title - artist).empty?

    words.intersect?(title - artist) && words.intersect?(artist - title)
  end

  def must_match?(token)
    return true if @query.corrections[token]&.include?(" ")
    return true if token.match?(/\A\d+\z/)

    Words::NUMBER_WORDS.key?(token) && @terms.any? { |word| word.match?(/\A\d+\z/) }
  end

  def compound_title?
    # Keep common words here: a missing space can join one to its neighbor.
    if @typed.size < @title_words.size && @typed.none? { |word| word.match?(/\d/) }
      return true if @typed.join == @title_words.join
    end
    return false if @words.size < 2

    joined = Words.fold(@words.join)
    @title_words.include?(joined) || @title_words.join == joined
  end

  def short_title_typo?
    return false if @words.size < 3 || @typed.size != @title_words.size

    differences = @typed.zip(@title_words).reject { |typed, title| typed == title }
    return false unless differences.one? && Words.short_typo?(*differences.first)

    (@typed & @title_words).count { |word| Words.significant?(word) } >= 2
  end

  def corrected_title?
    return false if @query.corrections.empty?

    words = @query.corrected_words.map { |word| Words.fold(word) }
    return true if words == @title_words
    return false if @query.tokens.one?

    words == @terms || words == @artist_words + @title_words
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
