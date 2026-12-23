class LrcLibClient
  class Transport
    HEADERS = {
      "Accept" => "application/json",
      "User-Agent" => "PrintLyrics/1.0 (+https://printlyrics.app)"
    }.freeze

    def initialize(connection: nil, sleeper: nil, clock: nil, jitter: nil)
      @sleeper = sleeper || ->(seconds) { sleep(seconds) }
      @clock = clock || DEFAULT_CLOCK
      @jitter = jitter || DEFAULT_JITTER
      @connection = connection || build_connection
    end

    def get(path, params = {}, not_found: false, retries: true, timeout: nil)
      budget = RetryBudget.new(@clock, retries:, timeout:)
      loop do
        response = request(path, params, budget)
        raise NotFoundError if not_found && response.status == 404
        next if RETRYABLE_STATUSES.include?(response.status) && wait_for_retry(budget, response)

        return parse_response(path, response, budget)
      end
    end

    private

    def build_connection
      Faraday.new(url: "https://lrclib.net", headers: HEADERS) do |faraday|
        faraday.options.timeout = RETRY_BUDGET_SECONDS
        faraday.options.open_timeout = OPEN_TIMEOUT
        faraday.adapter Faraday.default_adapter
      end
    end

    def request(path, params, budget)
      timeout = budget.next_timeout
      @connection.get(path, params) do |request|
        request.options.timeout = timeout
        request.options.open_timeout = [ timeout, OPEN_TIMEOUT ].min
      end
    rescue Faraday::Error, SocketError, SystemCallError => error
      retry if wait_for_retry(budget)

      raise service_error(path, budget, error:)
    end

    def parse_response(path, response, budget)
      raise service_error(path, budget, response:) unless response.success?

      JSON.parse(response.body)
    rescue JSON::ParserError => error
      raise service_error(path, budget, error:)
    end

    def wait_for_retry(budget, response = nil)
      return false unless budget.attempts_left?

      wait = retry_wait(response, budget.attempts)
      return false unless budget.retry_window?(wait)

      @sleeper.call(wait)
      true
    end

    # The header is the source's own instruction; without one, back off by a
    # jittered exponential wait that is long enough for a busy server to matter
    # and short enough that the visitor keeps waiting.
    def retry_wait(response, attempts)
      seconds = response&.headers&.[]("Retry-After").to_f
      return [ seconds, MAX_RETRY_WAIT ].min if seconds.positive?

      backoff = DEFAULT_RETRY_WAIT * (2 ** (attempts - 1))
      @jitter.call([ backoff, MAX_RETRY_WAIT ].min)
    end

    def service_error(path, budget, response: nil, error: nil)
      status = response&.status
      detail = response && failure_detail(response.body)
      summary = failure_summary(path, budget, status, error)
      summary += " (#{detail})" if detail.present?

      ServiceError.new(summary, endpoint: path, status:, detail:, attempts: budget.attempts, cause: error)
    end

    def failure_summary(path, budget, status, error)
      failure = error ? "request to #{path} failed with #{error.class}" : "answered #{status} for #{path}"
      attempts = budget.attempts
      "LRCLIB #{failure} after #{attempts} #{"attempt".pluralize(attempts)} in #{budget.elapsed.round(2)}s"
    end

    # LRCLIB explains its own overload in the body; keep that phrase for the
    # operator and discard everything else it sent.
    def failure_detail(body)
      parsed = JSON.parse(body.to_s)
      return unless parsed.is_a?(Hash)

      [ parsed["name"], parsed["message"] ].compact_blank.join(": ").presence
    rescue JSON::ParserError
      nil
    end
  end
end
