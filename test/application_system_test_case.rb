require "test_helper"

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  driven_by :selenium, using: :headless_chrome, screen_size: [ 1200, 900 ]

  # Turbo and the preview controller legitimately replace the document shortly
  # after a load. Chrome reports a node caught in that replacement as an
  # unclassified UnknownError instead of StaleElementReferenceError, so
  # Capybara does not retry the query. Map that one message onto the stale
  # error Capybara already retries, so the assertion runs against the new DOM.
  module RetryDetachedNodes
    DETACHED_NODE = /Node with given id does not belong to the document/

    def synchronize(seconds = nil, errors: nil, &block)
      super(seconds, errors: errors) do
        begin
          block.call
        rescue Selenium::WebDriver::Error::UnknownError => error
          raise unless error.message.match?(DETACHED_NODE)

          raise Selenium::WebDriver::Error::StaleElementReferenceError, error.message
        end
      end
    end
  end

  Capybara::Node::Base.prepend(RetryDetachedNodes)

  # Chrome 158 rejects Capybara 3.40's wildcard storage reset. Quit after
  # failure screenshots and before Rails resets Capybara, so each test starts
  # with fresh storage and no injected scripts.
  # https://github.com/teamcapybara/capybara/issues/2865
  def after_teardown
    page.driver.quit
    # Capybara caches the HTTP connection across browser restarts. Another
    # worker can take the old ChromeDriver port before the next test starts.
    page.driver.options.delete(:http_client)
  ensure
    super
  end

  # Install a script that runs before the page's own scripts on every
  # navigation in this test.
  def inject_on_new_document(source)
    page.driver.browser.execute_cdp("Page.addScriptToEvaluateOnNewDocument", source: source)
  end
end
