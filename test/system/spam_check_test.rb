require "application_system_test_case"

class SpamCheckTest < ApplicationSystemTestCase
  # Keeps the widget's options so a test decides when the challenge answers.
  WIDGET = <<~JS
    window.turnstile = {
      render: (element, options) => { window.challenge = { element, options }; return "widget" },
      remove: () => {}
    }
    window.answerChallenge = () => {
      const token = document.createElement("input")
      token.type = "hidden"
      token.name = "cf-turnstile-response"
      token.value = "a-token"
      window.challenge.element.append(token)
      window.challenge.options.callback("a-token")
    }
  JS

  test "a song request sent before the check finishes waits for its token" do
    tokens = Queue.new
    verifier = Object.new
    verifier.define_singleton_method(:verify) { |token, **| tokens << token; token == "a-token" }
    source = Object.new
    source.define_singleton_method(:search) { |*, **| [] }

    submit_during_challenge(verifier, source)

    assert_equal "A song nobody has", Feedback.sole.query
    assert_equal [ "a-token" ], Array.new(tokens.size) { tokens.pop }
  end

  private

  def request_missing_song
    inject_on_new_document(WIDGET)
    visit root_path
    fill_in "query", with: "A song nobody has"
    click_button "Search"
    assert_text "No matches found"
    click_button "Send request"
  end

  def complete_challenge
    assert_text "Running a quick spam check"
    assert_equal 0, Feedback.count
    page.execute_script("window.challenge.options['error-callback']()")
    assert_text "Running a quick spam check"

    page.execute_script("window.answerChallenge()")
    assert_text I18n.t("feedbacks.created")
  end

  def submit_during_challenge(verifier, source)
    with_turnstile_site_key("test-key") do
      with_turnstile_client(verifier) do
        with_lrc_lib_client(source) do
          request_missing_song

          complete_challenge
        end
      end
    end
  end
end
