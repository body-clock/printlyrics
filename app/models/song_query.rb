# The visitor's own words remain the reference for every LRCLIB result,
# even when it came from a broader search.
class SongQuery
  Attempt = Data.define(:kind, :params)
  ATTEMPT_LIMIT = 10
  FIELD_SEPARATOR = /\A(.+?)\s+(by|[-–—|])\s+(.+)\z/i

  attr_reader :tokens, :significant_tokens, :field_parts, :field_separator, :retry_title

  def initialize(raw)
    @tokens = Words.clean(raw)
    @significant_tokens = tokens.select { |token| Words.significant?(token) }
    parse_fields(raw.to_s)
  end

  def blank? = tokens.empty?
  def cleaned = tokens.join(" ")
  def folded_tokens = @folded_tokens ||= Words.fold_all(tokens)

  def each_attempt(&block)
    Attempts.new(self).each(&block)
  end

  def attempts = each_attempt.to_a

  # "Stand by Me" can be a title, and a dash doesn't tell us which side is the artist.
  def confident_split?
    field_separator == "by" && field_parts.all? { |part| part.split.size >= 2 }
  end

  def corrections
    @corrections ||= Vocabulary.current.corrections(tokens)
  end

  def corrected_words
    @corrected_words ||= begin
      corrected = tokens.map { |token| corrections.fetch(token, token) }
      # Remove the separator without trimming "Wedding Song" a second time.
      separator = tokens.index("by")
      corrected.delete_at(separator) if separator && field_separator == "by"
      corrected.flat_map(&:split)
    end
  end

  def accepts?(results)
    results.any? { |row| Match.new(self, row).accepted? }
  end

  def rank(results, accepted_only: false, &on_rejection)
    matches = results.map { |row| Match.new(self, row) }
    matches = accepted_matches(matches, &on_rejection) if accepted_only
    ranked_results(matches)
  end

  # Records worth asking the visitor about after every attempt was rejected.
  # Albums don't help tell these apart, so each recording appears once.
  def close_matches(results)
    matches = results.map { |row| CloseMatch.new(self, row) }.select(&:close?)
    ranked_results(matches).uniq { |row| [ row.title, row.artist ].map { |value| value.downcase.squish } }
  end

  private

  def accepted_matches(matches)
    groups = matches.group_by(&:rejection_reason)
    accepted = groups.delete(nil) || []
    yield groups.transform_values(&:size) if accepted.empty? && block_given?
    accepted
  end

  def ranked_results(matches)
    matches.each_with_index.sort_by { |match, index| [ *match.score, index ] }
      .map { |match, _| match.result }
  end

  def parse_fields(raw)
    structure = raw.unicode_normalize(:nfkc).gsub(Words::URL, " ").squish
    match = structure.match(FIELD_SEPARATOR)
    return unless match

    parts = [ match[1], match[3] ].map { |part| Words.clean(part).join(" ") }
    return if parts.any?(&:blank?)

    @field_parts = parts
    @field_separator = match[2].downcase
    @retry_title = match[1] if confident_split?
  end
end
