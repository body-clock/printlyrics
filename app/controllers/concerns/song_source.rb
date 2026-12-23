# The lyric source, and what happens when it cannot answer.
module SongSource
  extend ActiveSupport::Concern

  included do
    # Tests inject a fake source client through this seam.
    class_attribute :lrc_lib_client_factory, default: -> { LrcLibClient.new }
  end

  private

  def lrc_lib_client
    @lrc_lib_client ||= self.class.lrc_lib_client_factory.call
  end

  # A source failure is handled copy for the visitor, and an outage the source
  # owns is not a defect in this app: it becomes an Insights event, so a busy
  # or hung LRCLIB is visible without opening a fault nobody can act on. A
  # failure the client did not anticipate still opens one. Honeybadger receives
  # the endpoint, status, and the source's own explanation; the visitor's query
  # never leaves this method.
  def report_source_failure(error)
    Rails.logger.warn("LRCLIB unavailable during #{controller_name}##{action_name}: #{error.message}")
    detail = failure_details(error)
    if error.source_unavailable?
      Honeybadger.event("lrclib_source_failure", detail)
    else
      Honeybadger.notify(error, context: detail)
    end
  end

  def failure_details(error)
    {
      action: action_name,
      endpoint: error.endpoint,
      status: error.status,
      attempts: error.attempts,
      detail: error.detail
    }.compact
  end
end
