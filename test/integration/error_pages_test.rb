require "test_helper"

class ErrorPagesTest < ActionDispatch::IntegrationTest
  test "static errors provide a way home without loading the application" do
    %w[400 404 406-unsupported-browser 422 500].each do |name|
      get "/#{name}.html"

      assert_response :success
      assert_select "title", /#{name.to_i}/
      assert_select "meta[name=robots][content*='noindex']"
      assert_select "main h1", count: 1
      assert_select "main a[href=?]", root_path
      assert_select "script", count: 0
      assert_static_assets
    end
  end

  private

  def assert_static_assets
    assert_select "link[rel=stylesheet], main img" do |assets|
      assets.each do |asset|
        path = asset["href"] || asset["src"]
        assert File.file?(Rails.public_path.join(path.delete_prefix("/"))), path
      end
    end
  end
end
