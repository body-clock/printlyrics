class SongQuery::Words
  # Words a visitor wraps a title in. Only the edges are trimmed, so a title
  # that uses one of them in the middle keeps it.
  NOISE_WORDS = %w[
    lyrics lyric song songs music testo letra letras traducida
    official video audio hd hq remaster remastered
  ].freeze

  # Unlike "lyrics" or "hd", these are also words in real titles. They stay when
  # trimming would leave nothing to identify the song: "Your Song", "Song 2".
  TITLE_WORDS = %w[ song songs music video ].freeze

  # Function words carry no matching signal and are the tokens a record is most
  # likely to lack.
  STOP_WORDS = %w[
    a an and are at by for from ft feat featuring i in is it me my of on prod
    that the this to with you your
  ].freeze

  BRACKETED_NOISE = /[\[(][^\])]*(?:official|lyric|audio|video|hd|hq|remaster|live|performance)[^\])]*[\])]/i
  # A track listing's running time. Only bracketed, because "11:11" is a title.
  RUNNING_TIME = /[\[(]\s*\d{1,2}(?::\d{2}){1,2}\s*[\])]/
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
    normalized_text(text).split.reject { |token| fold(token).empty? }
  end

  def self.normalized_text(text)
    text.to_s.unicode_normalize(:nfkc)
      .gsub(URL, " ")
      .gsub(Regexp.union(BRACKETED_NOISE, RUNNING_TIME), " ")
      .gsub(/\b(\d)\s*[-–—]\s*(\d)\b/, '\1 to \2')
      .gsub(/[’‘`´]/, "'")
      .gsub(/[“”]/, " ")
      .downcase
      .gsub(/[^\p{Alnum}'\-\s]/u, " ")
  end
  private_class_method :normalized_text

  # Case is already folded; this drops the punctuation a source does not keep,
  # so "don't" and "dont" compare equal.
  def self.fold(token) = token.delete("'-")

  def self.fold_all(tokens) = tokens.map { |word| fold(word) }

  def self.without_accents(word)
    return word if word.ascii_only? || !word.match?(/\A\p{Latin}+\z/)

    word.unicode_normalize(:nfd).gsub(/\p{M}/, "")
  end

  def self.same_word?(left, right)
    return true if left == right
    return true if same_number?(left, right)
    return false if left.match?(/\A\d+\z/) || right.match?(/\A\d+\z/)
    return false if (left.length - right.length).abs > TYPO_DISTANCE
    return false unless long_enough_for_typo?(left, right)

    one_edit?(left, right)
  end

  def self.long_enough_for_typo?(left, right)
    left.length >= TYPO_LENGTH && right.length >= TYPO_LENGTH
  end
  private_class_method :long_enough_for_typo?

  def self.same_number?(left, right)
    NUMBER_WORDS[left] == right || NUMBER_WORDS[right] == left
  end
  private_class_method :same_number?

  # Only used with independent evidence from the rest of an ordered title.
  def self.short_typo?(left, right)
    return false unless [ left.size, right.size ].min == 3
    return false if (left.size - right.size).abs > TYPO_DISTANCE
    return false unless typo_candidate?(left) && typo_candidate?(right)
    return false if without_accents(left) == without_accents(right)

    one_edit?(left, right)
  end

  def self.typo_candidate?(word)
    word.match?(/\A\p{L}+\z/) && significant?(word) && !NUMBER_WORDS.key?(word)
  end
  private_class_method :typo_candidate?

  def self.variant?(left, right)
    return false unless long_enough_for_typo?(left, right)

    left[0, VARIANT_PREFIX] == right[0, VARIANT_PREFIX]
  end

  # With only one edit allowed, the first mismatch must be the edit.
  # Compare the remaining suffix after an insertion, substitution or swap.
  def self.one_edit?(left, right)
    left, right = right, left if left.size > right.size
    i = first_mismatch(left, right)
    return left[i..] == right[(i + 1)..] if left.size != right.size

    left[(i + 1)..] == right[(i + 1)..] || transposition?(left, right, i)
  end

  def self.first_mismatch(left, right)
    i = 0
    i += 1 while i < left.size && left[i] == right[i]
    i
  end

  def self.transposition?(left, right, i)
    left[i, 2] == right[i, 2].reverse && left[(i + 2)..] == right[(i + 2)..]
  end

  def self.wrapping?(token, rest)
    noise?(token) &&
      (!TITLE_WORDS.include?(fold(token)) || rest.any? { |word| significant?(word) && !single_digit?(word) })
  end
  private_class_method :one_edit?, :first_mismatch, :transposition?, :wrapping?

  def self.clean(text)
    list = tokenize(text)
    return [] if list.all? { |token| noise?(token) }

    list.shift while wrapping?(list.first, list.drop(1))
    list.pop while wrapping?(list.last, list[0...-1])
    list
  end

  def self.noise?(token) = NOISE_WORDS.include?(fold(token))
  def self.single_digit?(token) = token.match?(/\A\d\z/)

  def self.significant?(token)
    !STOP_WORDS.include?(fold(token)) && (token.length >= 2 || token.match?(/\d/))
  end
end
