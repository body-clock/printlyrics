# Understands what a visitor typed and judges whether a candidate is the song
# they asked for.
#
# LRCLIB's /api/search requires every token of the query to appear somewhere in
# a record, so one filler word ("lyrics", "by", "official") or one typo returns
# nothing at all — and it still answers some queries with an unrelated record.
# This object strips what the source chokes on, offers an ordered ladder of
# attempts from precise to broad, and scores every row that comes back against
# the visitor's own words before it is shown.
class SongQuery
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

  # "Title by Artist", "Artist - Title" and the dash variants of the same idea.
  # The separator is captured, and the "by" form is the only one whose direction
  # is unambiguous: a dash may put either side first.
  FIELD_SEPARATOR = /\A(.+?)\s+(by|[-–—|])\s+(.+)\z/i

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
  VARIANT_LIMIT = 1

  NUMBER_WORDS = %w[zero one two three four five six seven eight nine ten]
    .each_with_index.to_h { |word, number| [ word, number.to_s ] }.freeze

  # Correct spellings from public track and artist metadata. One more
  # specific request can reach a song that a search on its other words
  # alone buries beyond the source's twenty rows. No visitor data or IDs.
  SPELLINGS = [
    "alison", "anthem", "baby come back", "colors", "el paso", "grateful",
    "hold 'em", "illit", "its", "krauss", "obsessed", "plastique",
    "revivalists", "stookey", "texas", "together", "video phone"
  ].index_by { |word| word.delete(" '-") }.freeze

  # Except for digits, a token shorter than this carries little signal.
  MIN_SIGNIFICANT_LENGTH = 2

  # A query with this many meaningful words may be missing one the record does
  # not carry.
  SLACK_FROM = 4

  # The ladder is bounded: every attempt is another round trip to a source that
  # rate-limits, and a long query could otherwise ask a dozen times. The
  # precise attempts come first and the broadest tail is cut, not reordered.
  ATTEMPT_LIMIT = 10

  # Adjacent words, so a title and an artist the visitor put last are still
  # asked as a pair; only the first pair is not enough ("seven lucas graham").
  BIGRAM_LIMIT = 4

  # Every significant word on its own, longest first, because the word that
  # names the song is often the one the earlier ladder never reached. The four
  # longest are the most distinctive; asking all of them would be a query per
  # word.
  SINGLE_LIMIT = 4

  # A query minus one word, because the source requires every token: the word
  # the source cannot match is often one the visitor misspelled, and dropping it
  # leaves words the record does carry ("ashley kitchen light" for "ashley
  # mcbride kitchen light on"). Four covers the usual title/artist query; a
  # longer query drops its trailing qualifier first, because that is the word a
  # visitor most often appends.
  DROP_LIMIT = 4

  # What to ask the source. Every row that comes back is scored against the
  # query before it is shown: LRCLIB answers some exact queries with an
  # unrelated record, so the ask and the judgement are separate steps.
  Attempt = Data.define(:kind, :params) do
    # A stable key so the ladder never issues the same request twice.
    def request_key = [ kind, params.values ].join("\u0000")
  end

  def initialize(raw)
    @raw = raw.to_s
  end

  def blank? = tokens.empty?

  # What the visitor typed, with the wrapping a source cannot match removed.
  def cleaned = tokens.join(" ")

  # The ladder, most precise first. Callers stop at the first attempt whose rows
  # are accepted, so the common query costs one request.
  def attempts
    @attempts ||= build_attempts
  end

  # Closest first. Coverage says how much of the query the record carries;
  # then the title words the visitor never typed separate a clean title from
  # one with an appended qualifier ("Battle Belongs - Live"), and the artist
  # match separates the performer from a namesake. Source order is the last
  # tie-breaker, as before.
  def rank(results)
    query_tokens = tokens.map { |token| self.class.fold(token) }

    results.each_with_index
      .sort_by do |(result, index)|
        [ -covered(result), extra_title_words(result, query_tokens), -artist_words(result), index ]
      end
      .map(&:first)
  end

  def accepts?(results)
    # "Is This It" has no distinctive word, and "9 to 5" and "5 to 9"
    # have the same numbers. Require the complete title in order.
    return false if tokens.size < 2 && significant_tokens.empty?
    if significant_tokens.all? { |word| word.match?(/\A\d\z/) }
      return results.any? { |result| self.class.tokenize(result.title) == tokens }
    end

    results.any? { |result| covered(result) >= required }
  end

  # A title and an artist split out of the query, when the visitor separated
  # them. LRCLIB matches those fields more precisely than one keyword string.
  def field_parts
    return @field_parts if defined?(@field_parts)

    match = structure.match(FIELD_SEPARATOR)
    if match
      title = query_text(match[1])
      artist = query_text(match[3])
      if title.present? && artist.present?
        @field_separator = match[2].downcase
        @field_parts = [ title, artist ]
      end
    end

    @field_parts
  end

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

  def self.same_word?(left, right)
    return true if left == right
    return true if NUMBER_WORDS[left] == right || NUMBER_WORDS[right] == left
    return false if left.match?(/\A\d+\z/) || right.match?(/\A\d+\z/)
    return false if (left.length - right.length).abs > TYPO_DISTANCE
    return false if left.length < TYPO_LENGTH || right.length < TYPO_LENGTH

    edit_distance(left, right) <= TYPO_DISTANCE
  end

  # A word the source spells its own way, past what the edit budget reaches.
  # Both tokens need enough length to carry a stem before the stems are
  # compared, so a short word cannot be forgiven on three shared letters alone.
  def self.variant?(left, right)
    return false if left.length < TYPO_LENGTH || right.length < TYPO_LENGTH

    left[0, VARIANT_PREFIX] == right[0, VARIANT_PREFIX]
  end

  # Damerau-Levenshtein with adjacent transpositions, so "thtat" is one edit
  # from "that" rather than two.
  def self.edit_distance(left, right)
    distances = Array.new(left.length + 1) { Array.new(right.length + 1, 0) }

    (0..left.length).each { |row| distances[row][0] = row }
    (0..right.length).each { |column| distances[0][column] = column }

    (1..left.length).each do |row|
      (1..right.length).each do |column|
        cost = left[row - 1] == right[column - 1] ? 0 : 1
        distances[row][column] = [
          distances[row - 1][column] + 1,
          distances[row][column - 1] + 1,
          distances[row - 1][column - 1] + cost
        ].min

        if row > 1 && column > 1 && left[row - 1] == right[column - 2] && left[row - 2] == right[column - 1]
          distances[row][column] = [ distances[row][column], distances[row - 2][column - 2] + 1 ].min
        end
      end
    end

    distances[left.length][right.length]
  end

  private

  # Apostrophes and hyphens stay because they separate words ("blink-182");
  # `fold` removes them only for comparison.
  def tokens
    @tokens ||= strip_edge_noise(self.class.tokenize(@raw))
  end

  def significant_tokens
    @significant_tokens ||= tokens.reject do |token|
      stop_word?(token) || (token.length < MIN_SIGNIFICANT_LENGTH && !token.match?(/\d/))
    end
  end

  def build_attempts
    return [] if blank?

    ladder = []
    leading_fields = leading_field_parts
    leading_fields.each { |(title, artist)| append(ladder, :fields, { track_name: title, artist_name: artist }) }

    append(ladder, :keywords, { q: cleaned })
    append(ladder, :keywords, { q: corrected_words.join(" ") }) if corrections.any?
    numbered = tokens.map { |token| NUMBER_WORDS.fetch(token, token) }
    append(ladder, :keywords, { q: numbered.join(" ") }) if numbered != tokens
    append(ladder, :keywords, { q: significant_tokens.join(" ") })

    (field_candidates - leading_fields).each do |(title, artist)|
      append(ladder, :fields, { track_name: title, artist_name: artist })
    end

    append(ladder, :keywords, { q: significant_tokens.join }) if (2..3).cover?(significant_tokens.size)

    # On longer queries, a pair or a single word rarely identifies the
    # recording. Try keeping the rest of the phrase before those broad asks.
    if significant_tokens.size > DROP_LIMIT
      [ -1, -2, 0, 1 ].each { |index| append(ladder, :keywords, { q: without(index).join(" ") }) }
    end

    # The longest word is often the only one spelled correctly. Keep it
    # ahead of the pairs so it still fits within the request budget.
    longest_tokens(1).each { |token| append(ladder, :keywords, { q: token }) }

    significant_tokens.each_cons(2).first(BIGRAM_LIMIT).each do |pair|
      append(ladder, :keywords, { q: pair.join(" ") })
    end

    if (3..DROP_LIMIT).cover?(significant_tokens.size)
      significant_tokens.each_index do |index|
        append(ladder, :keywords, { q: without(index).join(" ") })
      end
    end

    longest_tokens(SINGLE_LIMIT).each { |token| append(ladder, :keywords, { q: token }) }

    ladder.first(ATTEMPT_LIMIT)
  end

  # The field forms worth asking: the parsed order, and for an ambiguous dash
  # the reverse. Track and artist are separate fields to the source, so a
  # wrong direction returns nothing rather than a wrong song.
  def field_candidates
    return [] unless field_parts

    candidates = [ field_parts ]
    candidates << field_parts.reverse unless field_separator == "by"
    candidates
  end

  def field_separator = @field_separator

  # A "Title by Artist" split whose sides are both multiword is precise enough
  # to ask first: one field request returns the song with its title and artist
  # clean, where a keyword request can rank a video title above it. A one-word
  # side after "by" is too often a phrase ("Stand by Me") for the strict field
  # query to answer.
  def leading_field_parts
    parts = field_parts
    return [] unless parts && field_separator == "by"
    return [] unless parts.all? { |part| part.split.size >= 2 }

    [ parts ]
  end

  # Title words the visitor did not type at all. A title with an appended
  # qualifier ("Battle Belongs - Live") carries one; the clean title carries
  # none.
  def extra_title_words(result, query_tokens)
    self.class.tokenize(result.title).map { |token| self.class.fold(token) }.count do |title_token|
      query_tokens.none? do |query_token|
        self.class.same_word?(title_token, query_token) || self.class.variant?(title_token, query_token)
      end
    end
  end

  # How many of the visitor's meaningful words name the performer. Exact and
  # typo-equal only: a three-letter prefix would match a concatenated artist
  # name against a split title ("Margaritaville" for "Margarita Ville").
  def artist_words(result)
    artist_tokens = self.class.tokenize(result.artist).map { |token| self.class.fold(token) }
    significant_tokens.count do |token|
      folded = self.class.fold(token)
      artist_tokens.any? { |candidate| self.class.same_word?(folded, candidate) }
    end
  end

  def longest_tokens(limit)
    significant_tokens.sort_by { |token| [ -self.class.fold(token).length, token ] }.first(limit)
  end

  def corrections
    @corrections ||= tokens.uniq.each_with_object({}) do |token, replacements|
      spelling = spelling_for(token)
      replacements[token] = spelling if spelling != token
    end
  end

  def corrected_words
    @corrected_words ||= begin
      corrected = tokens.map { |token| corrections.fetch(token, token) }
      # Drop the separator without trimming the title a second time.
      # "Wedding Song by ..." needs both title words.
      separator = tokens.index("by")
      corrected.delete_at(separator) if separator && field_parts && field_separator == "by"
      corrected.flat_map(&:split)
    end
  end

  def spelling_for(token)
    word = self.class.fold(token)
    return SPELLINGS[word] if SPELLINGS.key?(word)

    # An isolated word has no context. Only restore an exact split there.
    return token if tokens.one? || word.length < TYPO_LENGTH

    SPELLINGS.find do |candidate, _|
      self.class.same_word?(word, candidate) || (word.size == candidate.size + 1 && word.squeeze == candidate)
    end&.last || token
  end

  def without(index)
    tokens = significant_tokens.dup
    tokens.delete_at(index)
    tokens
  end

  def append(ladder, kind, params)
    return if params.values.all?(&:blank?)

    attempt = Attempt.new(kind: kind, params: params)
    return if ladder.any? { |existing| existing.request_key == attempt.request_key }

    ladder << attempt
  end

  # In one place because every comparison in this object is against the same
  # normalization: a query token and a record's title only match if both went
  # through here.
  #
  # Only the title and the artist count. The source matches album names too, so
  # a record can come back carrying a query word from its album alone, and an
  # album is not the song the visitor asked for.
  def covered(result)
    title_tokens = self.class.tokenize(result.title).map { |token| self.class.fold(token) }
    artist_tokens = self.class.tokenize(result.artist).map { |token| self.class.fold(token) }
    return significant_tokens.size if compounds?(title_tokens)
    return significant_tokens.size if matches_spelling?(title_tokens, artist_tokens)

    haystack = title_tokens + artist_tokens
    matches = significant_tokens.map do |token|
      folded = self.class.fold(token)
      if haystack.any? { |candidate| self.class.same_word?(folded, candidate) }
        :word
      elsif must_match?(token, haystack)
        return 0
      elsif haystack.any? { |candidate| self.class.variant?(folded, candidate) }
        :variant
      end
    end

    matches.count(:word) + [ matches.count(:variant), VARIANT_LIMIT ].min
  end

  # Neither a different number nor just the start of a split word
  # ("Video Games" for "Videophone") can use the missing-word allowance.
  def must_match?(token, haystack)
    return true if corrections[token]&.include?(" ")
    return true if token.match?(/\A\d+\z/)

    NUMBER_WORDS.key?(token) && haystack.any? { |word| word.match?(/\A\d+\z/) }
  end

  # A fused word cannot match the individual title tokens. Accept its
  # correction only as a complete title, with the artist if supplied.
  def matches_spelling?(title_tokens, artist_tokens)
    return false if corrections.empty?

    words = corrected_words.map { |word| self.class.fold(word) }
    return true if words == title_tokens
    return false if tokens.one?

    words == title_tokens + artist_tokens || words == artist_tokens + title_tokens
  end

  # A title the source stores as one word and the visitor typed as two, which
  # the per-word comparison can never cover: "margarita ville" against
  # "Margaritaville". Only the title is compared: the artist is not the song,
  # and "back street" matching the artist "Backstreet Boys" would show a
  # different song. Both sides are folded, and the whole query has to form the
  # title, so two words that merely start alike are still a different title.
  def compounds?(title_tokens)
    return false if significant_tokens.size < 2

    joined = significant_tokens.map { |token| self.class.fold(token) }.join
    return false if joined.empty?

    title_tokens.include?(joined) || title_tokens.join == joined
  end

  def required
    significant_tokens.size >= SLACK_FROM ? significant_tokens.size - 1 : significant_tokens.size
  end

  def stop_word?(token) = STOP_WORDS.include?(self.class.fold(token))

  def strip_edge_noise(list)
    list = list.dup
    list.shift while list.any? && NOISE_WORDS.include?(self.class.fold(list.first))
    list.pop while list.any? && NOISE_WORDS.include?(self.class.fold(list.last))
    list
  end

  def query_text(text) = strip_edge_noise(self.class.tokenize(text)).join(" ")

  # Punctuation is kept here so " - " is still visible to FIELD_SEPARATOR.
  def structure
    @structure ||= @raw
      .unicode_normalize(:nfkc)
      .gsub(URL, " ")
      .gsub(/[’‘`´]/, "'")
      .gsub(/[“”]/, " ")
      .gsub(/\s+/, " ")
      .strip
  end
end
