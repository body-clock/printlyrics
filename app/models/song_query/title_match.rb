# Evidence from the whole title can account for a missing word that a
# token-by-token comparison would reject.
class SongQuery::TitleMatch
  Words = SongQuery::Words

  def initialize(query, title:, artist:)
    @query = query
    @words = query.significant_tokens
    @typed = query.folded_tokens
    @title_words = title
    @artist_words = artist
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

  def alternate_spelling?
    short_title_typo? || accent_match? || corrected_title?
  end

  private

  def short_title_typo?
    return false if @words.size < 3 || @typed.size != @title_words.size

    differences = @typed.zip(@title_words).reject { |typed, title| typed == title }
    return false unless differences.one? && Words.short_typo?(*differences.first)

    (@typed & @title_words).count { |word| Words.significant?(word) } >= 2
  end

  def corrected_title?
    return false if @query.corrections.empty?

    words = Words.fold_all(@query.corrected_words)
    return true if words == @title_words
    return false if @query.tokens.one?

    return true if words == @title_words + @artist_words || words == @artist_words + @title_words

    title_and_partial_artist?(words)
  end

  # "Dejavu Olivia" names the whole title and only part of "Olivia Rodrigo".
  def title_and_partial_artist?(words)
    size = @title_words.size
    rest = if words.first(size) == @title_words then words.drop(size)
    elsif words.last(size) == @title_words then words[0...-size]
    end
    return false if rest.blank?

    rest.any? { |word| Words.significant?(word) } && (rest - @artist_words).empty?
  end

  # An accent can change a short word's meaning. Each field must contribute
  # a word the other lacks, and every significant word must match exactly
  # once accents are removed.
  def accent_match?
    return false if @words.size < 2
    return false if ascii_only?

    words = @words.map { |word| Words.without_accents(Words.fold(word)) }
    title = @title_words.map { |word| Words.without_accents(word) }
    artist = @artist_words.map { |word| Words.without_accents(word) }

    distinct_fields?(words, title, artist)
  end

  def ascii_only?
    @words.all?(&:ascii_only?) && @title_words.all?(&:ascii_only?) && @artist_words.all?(&:ascii_only?)
  end

  def distinct_fields?(words, title, artist)
    return false unless (words - title - artist).empty?

    words.intersect?(title - artist) && words.intersect?(artist - title)
  end
end
