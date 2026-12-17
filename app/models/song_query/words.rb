class SongQuery::Words
  # Words a visitor wraps a title in. Only the edges are trimmed, so a title
  # that uses one of them in the middle keeps it.
  NOISE_WORDS = %w[
    lyrics lyric song songs music testo letra letras traducida
    official video audio hd hq remaster remastered
  ].freeze

  # Function words carry no matching signal and are the tokens a record is most
  # likely to lack.
  STOP_WORDS = %w[
    a an and are at by for from ft feat featuring i in is it me my of on prod
    that the this to with you your
  ].freeze

  BRACKETED_NOISE = /[\[(][^\])]*(?:official|lyric|audio|video|hd|hq|remaster|live|performance)[^\])]*[\])]/i
  URL = %r{https?://\S+}i

  # Two tokens count as the same word when they are equal or one edit apart
  # (adjacent transpositions included), which recovers "Marroon" for "Maroon"
  # and "thtat" for "that" without a dictionary. Deliberately not a prefix
  # match: "down" is a prefix of "downey", and that is a different song.
  TYPO_LENGTH = 4
  TYPO_DISTANCE = 1

  # What the edit budget above cannot reach: the source's own spelling of a word
  # the visitor spelled another way — its "Taio Cruz" for "Taio Cruise", which
  # is three edits from the visitor's word and no prefix of it. One such word
  # per record is forgiven and no more, because two words that only start alike
  # are otherwise a different song that happens to be spelled the same way.
  VARIANT_PREFIX = 3

  NUMBER_WORDS = %w[zero one two three four five six seven eight nine ten]
    .each_with_index.to_h { |word, number| [ word, number.to_s ] }.freeze

  def self.tokenize(text)
    text.to_s
      .unicode_normalize(:nfkc)
      .gsub(URL, " ")
      .gsub(BRACKETED_NOISE, " ")
      .gsub(/\b(\d)\s*[-–—]\s*(\d)\b/, '\1 to \2')
      .gsub(/[’‘`´]/, "'")
      .gsub(/[“”]/, " ")
      .downcase
      .gsub(/[^\p{Alnum}'\-\s]/u, " ")
      .split
      .reject { |token| fold(token).empty? }
  end

  # Case is already folded; this drops the punctuation a source does not keep,
  # so "don't" and "dont" compare equal.
  def self.fold(token) = token.delete("'-")

  def self.without_accents(word)
    return word if word.ascii_only? || !word.match?(/\A\p{Latin}+\z/)

    word.unicode_normalize(:nfd).gsub(/\p{M}/, "")
  end

  def self.same_word?(left, right)
    return true if left == right
    return true if NUMBER_WORDS[left] == right || NUMBER_WORDS[right] == left
    return false if left.match?(/\A\d+\z/) || right.match?(/\A\d+\z/)
    return false if (left.length - right.length).abs > TYPO_DISTANCE
    return false if left.length < TYPO_LENGTH || right.length < TYPO_LENGTH

    one_edit?(left, right)
  end

  # Only used with independent evidence from the rest of an ordered title.
  def self.short_typo?(left, right)
    return false unless [ left.size, right.size ].min == 3
    return false if (left.size - right.size).abs > TYPO_DISTANCE
    [ left, right ].each do |word|
      return false unless word.match?(/\A\p{L}+\z/) && significant?(word)
      return false if NUMBER_WORDS.key?(word)
    end
    return false if without_accents(left) == without_accents(right)

    one_edit?(left, right)
  end

  def self.variant?(left, right)
    return false if left.length < TYPO_LENGTH || right.length < TYPO_LENGTH

    left[0, VARIANT_PREFIX] == right[0, VARIANT_PREFIX]
  end

  # With only one edit allowed, the first mismatch must be the edit.
  # Compare the remaining suffix after an insertion, substitution or swap.
  def self.one_edit?(left, right)
    left, right = right, left if left.size > right.size
    i = 0
    i += 1 while i < left.size && left[i] == right[i]
    return left[i..] == right[(i + 1)..] if left.size != right.size
    return true if left[(i + 1)..] == right[(i + 1)..]

    left[i, 2] == right[i, 2].reverse && left[(i + 2)..] == right[(i + 2)..]
  end
  private_class_method :one_edit?

  def self.clean(text)
    list = tokenize(text)
    list.shift while list.any? && NOISE_WORDS.include?(fold(list.first))
    list.pop while list.any? && NOISE_WORDS.include?(fold(list.last))
    list
  end

  def self.significant?(token)
    !STOP_WORDS.include?(fold(token)) && (token.length >= 2 || token.match?(/\d/))
  end
end
