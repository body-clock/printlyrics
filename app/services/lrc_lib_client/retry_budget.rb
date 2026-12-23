class LrcLibClient
  # Each request and its retries share one deadline, even when the same
  # transport is used for several lookups.
  class RetryBudget
    attr_reader :attempts

    def initialize(clock, retries:, timeout:)
      @clock = clock
      @started_at = clock.call
      @seconds = timeout || RETRY_BUDGET_SECONDS
      @limit = retries ? MAX_ATTEMPTS : 1
      @attempts = 0
    end

    def elapsed = @clock.call - @started_at

    def attempts_left? = attempts < @limit

    def next_timeout
      remaining = attempts.zero? ? @seconds : @seconds - elapsed
      @attempts += 1
      [ remaining, MIN_RETRY_WINDOW ].max
    end

    # Measure after the answer arrives, since a slow response consumes
    # the same budget as the wait.
    def retry_window?(wait)
      @seconds - elapsed - wait > MIN_RETRY_WINDOW
    end
  end
end
