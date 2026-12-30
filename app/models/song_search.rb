class SongSearch
  include ActiveModel::Model
  include ActiveModel::Attributes

  # How long a visitor waits while the ladder climbs. Each attempt is another
  # round trip to a source that may be slow or busy, and the first attempt has
  # already asked the question, so the budget bounds the stacking rather than
  # the single request's own timeout.
  DEADLINE_SECONDS = 5.0

  # A rung cannot hear an answer in the last half second, and a timed-out
  # request costs the visitor the same wait as a slow one that answers. A late
  # rung may overrun the deadline by this much rather than fire a request fated
  # to time out; the loop still stops between attempts once the budget is spent.
  MIN_ATTEMPT_SECONDS = 1.5

  # The source answers one search with up to twenty records; the panel shows
  # five. The cap applies after scoring, so the closest records are the ones
  # that survive rather than the source's first five.
  RESULT_LIMIT = 5

  # A guess is worth less than an answer, and the ways out of a miss sit below
  # the guesses in the same panel.
  CLOSE_MATCH_LIMIT = 3

  DEFAULT_CLOCK = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }

  attribute :query, :string

  validates :query, presence: true
  validates :query, length: { maximum: 200 }

  attr_reader :results, :attempts, :deadline_reached, :elapsed_ms, :retry_title

  # Raises LrcLibClient::ServiceError when the source is unavailable. Callers
  # translate that into user copy and an HTTP status. Tests inject a clock to
  # drive the deadline without waiting.
  def perform(client:, clock: nil, limit: RESULT_LIMIT)
    return false unless valid?

    @song_query = SongQuery.new(query)
    @retry_title = @song_query.retry_title
    @attempts, @rejected = [], []
    @close_matches = nil
    @deadline_reached = false
    @results = find_results(client, clock || DEFAULT_CLOCK, limit)
    true
  end

  def empty?
    results&.empty?
  end

  # Guesses for the visitor to judge after a miss: songs verified here that the
  # spelling suggests, then records the source returned. Found when asked for,
  # because a pasted setlist never shows them.
  def close_matches
    return [] unless empty?

    @close_matches ||= (@song_query.suggestions + @song_query.close_matches(@rejected))
      .uniq(&:recording_key).first(CLOSE_MATCH_LIMIT)
  end

  private

  # Walks the query's attempts from precise to broad and stops at the first one
  # that answers, so a query the source can match costs a single request.
  #
  # Every row is scored against the visitor's own words before it is shown,
  # whichever attempt produced it: LRCLIB answers some exact queries with an
  # unrelated record, and a wrong sheet is worse than no sheet. A tier whose
  # rows all fail scoring is skipped rather than answered with. If every tier
  # fails, the rows that carry a title the visitor typed in full are kept aside
  # for `close_matches`, where the visitor can judge them.
  def find_results(client, clock, limit)
    started_at = clock.call
    each_response(client, clock, started_at) do |rows|
      accepted = rank(rows)
      return accepted.first(limit) if accepted.any?
      @rejected.concat(rows)
    end
    @elapsed_ms = ((clock.call - started_at) * 1000).round
    []
  end

  def each_response(client, clock, started_at)
    failure = nil
    each_attempt(clock, started_at) do |attempt, remaining|
      rows = request(client, attempt, remaining:) { |error| failure = error }
      next unless rows

      @attempts << { kind: attempt.kind, params: attempt.params, candidates: rows.size }
      yield rows unless rows.empty?
    end
    # A later hit wins, but a failed attempt means we cannot declare a miss.
    raise failure if failure
  end

  def each_attempt(clock, started_at)
    @song_query.each_attempt.with_index do |attempt, index|
      remaining = started_at + DEADLINE_SECONDS - clock.call
      if index.positive? && remaining <= 0
        @deadline_reached = true
        break
      end
      yield attempt, remaining
    end
  end

  def rank(rows)
    @song_query.rank(rows, accepted_only: true) { |counts| @attempts.last[:rejections] = counts }
  end

  def request(client, attempt, remaining:)
    timeout = attempt_timeout(remaining)
    return client.search_by_fields(**attempt.params, retries: true, timeout:) if attempt.kind == :fields

    client.search(attempt.params[:q], retries: true, timeout:)
  rescue LrcLibClient::ServiceError => error
    # A source-wide refusal stops the search. A transport failure can be
    # specific to this request, so another attempt may still answer.
    raise if LrcLibClient::RETRYABLE_STATUSES.include?(error.status)

    yield error
    nil
  end

  def attempt_timeout(remaining)
    # The budget is checked between attempts, but a single request can outlast
    # it: the client's own read timeout is longer than the ladder's deadline.
    # Passing what is left makes the deadline the visitor sees true, and a late
    # rung gets a usable floor rather than a sliver that only records a timeout.
    # An attempt that still runs with no time left (only the first can) gets the
    # full budget.
    remaining.positive? ? [ remaining, MIN_ATTEMPT_SECONDS ].max : DEADLINE_SECONDS
  end
end
