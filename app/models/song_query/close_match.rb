# The visitor typed the whole title and something else the record lacks,
# usually a misspelled or half-typed artist. That is not enough to answer
# with, but it is enough to ask about. Without its artist, the title needs
# two words and half of the query: many songs are called "Hope", and nothing
# here says which one the visitor meant.
class SongQuery::CloseMatch < SongQuery::Match
  def close?
    return false if %i[insufficient_terms ordered_title].include?(rejection_reason)

    title = significant_title_words
    return false unless title.any? && title.all? { |word| typed?(word) }

    named_artist? || (title.many? && title.size * 2 >= @words.size)
  end

  private

  def significant_title_words
    @title_words.select { |word| Words.significant?(word) }.uniq
  end

  def typed?(word) = @typed.any? { |typed| Words.same_word?(typed, word) }

  # A band named after its own song would otherwise vouch for itself. The whole
  # name joined up covers a missing space.
  def named_artist?
    names = [ *@artist_words, @artist_words.join ] - @title_words
    names.any? { |word| Words.significant?(word) && typed?(word) }
  end
end
