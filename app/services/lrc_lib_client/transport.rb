class LrcLibClient
  class Transport
    def initialize(connection: nil, sleeper: nil, clock: nil, jitter: nil)
      @sleeper = sleeper || ->(seconds) { sleep(seconds) }
      @clock = clock || DEFAULT_CLOCK
      @jitter = jitter || DEFAULT_JITTER
      @connection = connection || Faraday.new(
        url: "https://lrclib.net",
        headers: {
          "Accept" => "application/json",
          "User-Agent" => "PrintLyrics/1.0 (+https://printlyrics.app)"
        }
      ) do |faraday|
        faraday.options.timeout = RETRY_BUDGET_SECONDS
        faraday.options.open_timeout = OPEN_TIMEOUT
        faraday.adapter Faraday.default_adapter
      end
    end

    def get(path, params = {}, not_found: false, retries: true, timeout: nil)
      attempts = 0
      started_at = @clock.call
      budget = timeout || RETRY_BUDGET_SECONDS
      max_attempts = retries ? MAX_ATTEMPTS : 1

      loop do
        # The first attempt gets the whole budget; each retry gets what the
        # previous request and wait left. The floor keeps a retry that the
        # affordability check approved from being handed a timeout too small to
        # hear any answer.
        elapsed = attempts.zero? ? 0.0 : @clock.call - started_at
        request_timeout = [ budget - elapsed, MIN_RETRY_WINDOW ].max
        attempts += 1

        response = begin
          @connection.get(path, params) do |request|
            request.options.timeout = request_timeout
            request.options.open_timeout = [ request_timeout, OPEN_TIMEOUT ].min
          end
        rescue Faraday::Error, SocketError, SystemCallError => error
          wait = retry_wait(nil, attempts)
          if attempts < max_attempts && retry_window?(started_at, budget, wait)
            @sleeper.call(wait)
            next
          end

          raise service_error(path, attempts, started_at, error: error)
        end
        raise NotFoundError if not_found && response.status == 404

        if RETRYABLE_STATUSES.include?(response.status) && attempts < max_attempts
          wait = retry_wait(response, attempts)
          if retry_window?(started_at, budget, wait)
            @sleeper.call(wait)
            next
          end
        end

        raise service_error(path, attempts, started_at, response: response) unless response.success?

        return JSON.parse(response.body)
      end
    rescue JSON::ParserError => error
      raise service_error(path, attempts, started_at, error: error)
    end

    private

    # A retry is worth sending only when another attempt fits inside the budget
    # after its wait. Measured after the answer arrived, not before, because a
    # slow response consumes the same budget as the wait.
    def retry_window?(started_at, budget, wait)
      budget - (@clock.call - started_at) - wait > MIN_RETRY_WINDOW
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

    def service_error(path, attempts, started_at, response: nil, error: nil)
      status = response&.status
      detail = response && failure_detail(response.body)
      elapsed = (@clock.call - started_at).round(2)
      summary =
        if error
          "LRCLIB request to #{path} failed with #{error.class} after #{attempts} #{"attempt".pluralize(attempts)} in #{elapsed}s"
        else
          "LRCLIB answered #{status} for #{path} after #{attempts} #{"attempt".pluralize(attempts)} in #{elapsed}s"
        end
      summary += " (#{detail})" if detail.present?

      ServiceError.new(summary, endpoint: path, status: status, detail: detail, attempts: attempts, cause: error)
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
