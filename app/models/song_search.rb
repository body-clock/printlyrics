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

  attr_reader :results, :close_matches, :attempts, :deadline_reached, :elapsed_ms, :retry_title

  # Raises LrcLibClient::ServiceError when the source is unavailable. Callers
  # translate that into user copy and an HTTP status. Tests inject a clock to
  # drive the deadline without waiting.
  def perform(client:, clock: nil, limit: RESULT_LIMIT)
    return false unless valid?

    @limit = limit
    @attempts = []
    @close_matches = []
    @deadline_reached = false
    @results = find_results(client, clock || DEFAULT_CLOCK)
    true
  end

  def empty?
    results&.empty?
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
  # in `close_matches` for the visitor to judge.
  def find_results(client, clock)
    song_query = SongQuery.new(query)
    @retry_title = song_query.retry_title
    started_at = clock.call
    expires_at = started_at + DEADLINE_SECONDS
    failure = nil
    rejected = []

    song_query.each_attempt.with_index do |attempt, index|
      remaining = expires_at - clock.call
      if index.positive? && remaining <= 0
        @deadline_reached = true
        break
      end

      begin
        # The client retries a busy source within the time this rung has left,
        # with backoff and jitter, so a transient overload still answers the
        # visitor's precise query. An answer with a status is about the source
        # rather than this query — a rate limit, an edge error, its overload
        # refusal — so once the client's attempts are spent the next rung would
        # meet the same refusal and the ladder ends. A timeout or connection
        # failure is about the request, so the ladder still tries on.
        rows = request(client, attempt, remaining: remaining)
      rescue LrcLibClient::ServiceError => error
        raise if LrcLibClient::RETRYABLE_STATUSES.include?(error.status)

        failure = error
        next
      end

      @attempts << { kind: attempt.kind, params: attempt.params, candidates: rows.size }
      next if rows.empty?

      accepted = song_query.rank(rows, accepted_only: true) do |counts|
        @attempts.last[:rejections] = counts
      end
      return accepted.first(@limit) if accepted.any?

      rejected.concat(rows)
    end

    # A failure on a broad attempt must not hide a later hit, but a search that
    # produced no result is still an outage rather than a miss: the caller has
    # to tell the visitor the source failed, not that the song does not exist.
    raise failure if failure

    # Still a miss: these are offered as a question, never as the answer.
    @close_matches = song_query.close_matches(rejected).first(CLOSE_MATCH_LIMIT)
    @elapsed_ms = ((clock.call - started_at) * 1000).round
    []
  end

  def request(client, attempt, remaining:)
    # The budget is checked between attempts, but a single request can outlast
    # it: the client's own read timeout is longer than the ladder's deadline.
    # Passing what is left makes the deadline the visitor sees true, and a late
    # rung gets a usable floor rather than a sliver that only records a timeout.
    # An attempt that still runs with no time left (only the first can) gets the
    # full budget.
    timeout = if remaining.positive?
      [ remaining, MIN_ATTEMPT_SECONDS ].max
    else
      DEADLINE_SECONDS
    end

    case attempt.kind
    when :fields
      client.search_by_fields(**attempt.params, retries: true, timeout: timeout)
    else
      client.search(attempt.params[:q], retries: true, timeout: timeout)
    end
  end
end
