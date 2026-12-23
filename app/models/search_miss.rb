# One row per completed, empty search, independent of browser analytics and
# of whether the visitor chooses to send feedback.
class SearchMiss < ApplicationRecord
  RETENTION_PERIOD = 180.days
  LINKS_AND_EMAILS = %r{(?:https?://|www\.|/(?:lyrics|songbooks|setlists)/)\S+|\S+@\S+}i

  scope :recent, -> { order(created_at: :desc, id: :desc) }

  def self.record(search, in_songbook:, visit_sheet_count:)
    query = search.query.gsub(LINKS_AND_EMAILS, "[redacted]")
    create!(**diagnostics(search, query), in_songbook:, visit_sheet_count:)
  rescue ActiveRecord::ActiveRecordError => error
    # A failed write must leave the manual form available. Database errors
    # can include the statement and its values, so log only the error class.
    Rails.logger.warn("Could not record search miss (#{error.class})")
  end

  def self.diagnostics(search, query)
    # Tokenization can turn an address into separate search terms. Keep the
    # diagnostic counts but omit all request text when redacting a query.
    attempts = search.attempts
    attempts = attempts.map { |attempt| attempt.except(:params) } if query != search.query

    { query: query.first(200), attempts:, elapsed_ms: search.elapsed_ms, deadline_reached: search.deadline_reached }
  end
  private_class_method :diagnostics

  def self.purge_expired!
    where(created_at: ..RETENTION_PERIOD.ago).delete_all
  end

  def reason
    return "no_terms" if attempts.empty?
    return "rejected" if attempts.any? { |attempt| attempt.fetch("candidates").positive? }

    "no_candidates"
  end

  # A candidate can recur on several attempts. Count a given reason only
  # once per submission when summarizing the private report.
  def rejection_reasons
    attempts.flat_map { |attempt| attempt.fetch("rejections", {}).keys }.uniq
  end

  # Describe the wording without guessing whether someone typed a lyric,
  # title or artist. "Stand by Me" has a separator too.
  def query_shape
    return "redacted" if query.include?("[redacted]")

    parsed = SongQuery.new(query)
    return "title_artist_separator" if parsed.field_parts

    term_count_label(parsed.tokens.size)
  end

  private

  def term_count_label(count)
    case count
    when 0 then "no_terms"
    when 1 then "one_term"
    when 2..5 then "two_to_five_terms"
    else "six_or_more_terms"
    end
  end
end
