require "timeout"

require "selenium/webdriver"
require "capybara/selenium/driver_specializations/chrome_driver"

# Capybara 3.40.0 resets a session by sending `Storage.clearDataForOrigin`
# with the origin `*`, which Chrome 158+ rejects as an invalid URL
# (https://github.com/teamcapybara/capybara/issues/2865), failing every `:js`
# example in its teardown. Send the origin of the application server instead.
# A Capybara release that stops sending the wildcard origin makes this
# unnecessary.
module ClearStorageForAppOrigin
  private

  def execute_cdp(cmd, params = {})
    if cmd == "Storage.clearDataForOrigin" && params[:origin] == "*"
      params = params.merge(origin: Capybara.current_session.server.base_url)
    end

    super(cmd, params)
  end
end

Capybara::Selenium::Driver::ChromeDriver.prepend(ClearStorageForAppOrigin)

Capybara.register_driver :headless_chrome do |app|
  # `--disable-dev-shm-usage` keeps Chrome off the small `/dev/shm` of CI
  # runners and containers, where exhausting it crashes the renderer.
  options = Selenium::WebDriver::Chrome::Options.new(
    args: %w[--no-sandbox --headless --disable-dev-shm-usage],
  )

  # Point Selenium at a specific Chrome binary, e.g. inside a container
  # without a system-wide Chrome installation.
  if ENV["CHROME_BIN"]
    options.binary = ENV["CHROME_BIN"]
  end

  # Capture the browser console so that failing examples can dump it.
  options.add_option("goog:loggingPrefs", { browser: "ALL" })

  Capybara::Selenium::Driver.new(
    app,
    browser: :chrome,
    options: options,
  )
end

Capybara.server = :webrick
Capybara.javascript_driver = :headless_chrome

RSpec.configure do |config|
  # A crashed browser can leave the driver waiting forever: fail the example
  # with a backtrace instead of eating the job's runtime cap.
  config.around(:each, :js) do |example|
    Timeout.timeout(300) { example.run }
  end
end
