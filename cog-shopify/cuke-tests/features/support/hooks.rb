require 'rubygems'
require 'page-object'
require 'watir'
require 'page-object/page_factory'
require 'log4r'
require 'cucumber'
require 'selenium-webdriver'
require 'fig_newton'
require 'watir-screenshot-stitch'
require 'mini_magick'
require 'rspec/retry'
require 'fileutils'

Selenium::WebDriver::Chrome.path = 'C:\Program Files (x86)\Google\Chrome_new\chrome-win64\chrome-win64\chrome.exe'
$code_retry = 4

# Ensure screenshots directory exists at startup
FileUtils.mkdir_p('./screenshots')

# ─── Helper: open browser with retry ─────────────────────────────────────────
# FIX: also rescues Selenium::WebDriver::Error::WebDriverError
# which is thrown when ChromeDriver port is busy or driver crashes on startup
def open_browser(options: nil)
  retries = 0
  browser = nil
  begin
    browser = options ? Watir::Browser.new(:chrome, options: options) : Watir::Browser.new(:chrome)
    browser
  rescue Net::ReadTimeout,
      Errno::ECONNREFUSED,
      Selenium::WebDriver::Error::WebDriverError => e
    retries += 1
    # ── Clean up any partial browser before retrying ──
    begin
      browser&.close
    rescue => close_err
      puts "Could not cleanly close browser on retry: #{close_err.message}"
    ensure
      browser = nil
      system("taskkill /f /im chrome.exe /t > nul 2>&1")
    end

    if retries < 3
      warn "Browser session failed (attempt #{retries}): #{e.message}. Retrying..."
      sleep 2
      retry
    else
      raise RuntimeError, "Could not start Chrome after #{retries} attempts: #{e.message}"
    end
  end
end

# ─── Helper: navigate with error handling ────────────────────────────────────
def navigate_to_site(browser, url)
  browser.goto url
rescue Net::ReadTimeout,
    Errno::ECONNREFUSED,
    Selenium::WebDriver::Error::WebDriverError => e
  if !browser.exist?
    system("taskkill /f /im chrome.exe /t > nul")
    raise RuntimeError, "Browser died navigating to #{url}: #{e.message}"
  else
    raise RuntimeError, "Error navigating to #{url}: #{e.class} - #{e.message}"
  end
end

# ─── Helper: common browser setup ────────────────────────────────────────────
def setup_browser(browser)
  browser.window.maximize
  browser.driver.manage.timeouts.implicit_wait = 0
  browser.cookies.clear
  browser.driver.manage.window.maximize
  PageObject.default_element_wait = 30
  PageObject.javascript_framework = :jquery
end

# ─── Helper: safe browser close ──────────────────────────────────────────────
def close_browser(browser)
  browser&.quit if browser&.exist?
rescue => e
  puts "Browser close error: #{e.message}"
end

# ─────────────────────────────────────────────────────────────────────────────
Before('not @google_pay', 'not @paypal', 'not @afterpay', 'not @zip',
       'not @laybuy', 'not @payflex', 'not @ipay', 'not @klarna', 'not @gpay_co_page') do |scenario|
  ENV['HTTP_PROXY'] = ENV['http_proxy'] = nil
  DataMagic.load_for_scenario(scenario)
  @browser = open_browser
  navigate_to_site(@browser, "https://storefront:Topography21@ci.cottonon.com/AU/")
  setup_browser(@browser)
end

# ─────────────────────────────────────────────────────────────────────────────
# NOTE: execute_script here sets webdriver property on the initial blank page
# only. It is lost on navigation. This matches original behaviour.
# If stealth is needed after navigation, switch to CDP like @gpay_co_page does.
Before('@google_pay_express') do |scenario|
  ENV['HTTP_PROXY'] = ENV['http_proxy'] = nil
  DataMagic.load_for_scenario(scenario)
  options = Selenium::WebDriver::Chrome::Options.new
  options.add_argument('--disable-blink-features=AutomationControlled')
  options.add_argument('--exclude-switches=enable-automation')
  @browser = open_browser(options: options)
  @browser.execute_script("Object.defineProperty(navigator, 'webdriver', {get: () => undefined})")
  navigate_to_site(@browser, "https://storefront:Topography21@ci.cottonon.com/AU/")
  setup_browser(@browser)
end

# ─────────────────────────────────────────────────────────────────────────────
Before('@gpay_co_page') do |scenario|
  ENV['HTTP_PROXY'] = ENV['http_proxy'] = nil
  DataMagic.load_for_scenario(scenario)
  options = Selenium::WebDriver::Chrome::Options.new
  options.add_argument("--disable-blink-features=AutomationControlled")
  options.add_argument("--no-sandbox")
  options.add_argument("--disable-dev-shm-usage")
  @browser = open_browser(options: options)
  @browser.driver.execute_cdp(
      "Page.addScriptToEvaluateOnNewDocument",
      source: "Object.defineProperty(navigator, 'webdriver', {get: () => undefined})"
  )
  navigate_to_site(@browser, "https://storefront:Topography21@ci.cottonon.com/AU/")
  setup_browser(@browser)
end

# ─────────────────────────────────────────────────────────────────────────────
After do |scenario|
  begin
    if scenario.passed?
      puts 'Scenario Passed !'
    else
      puts 'Scenario Failed !'
      p Time.now.strftime("%d/%m/%Y %H:%M")
      begin
        take_screenshot(scenario)
      rescue Net::ReadTimeout => e
        if !@browser&.exist?
          system("taskkill /f /im chrome.exe /t > nul")
        else
          puts "ReadTimeout during screenshot: #{e.message}"
        end
      rescue => e
        puts "Screenshot failed: #{e.class} - #{e.message}"
      end
    end
  ensure
    close_browser(@browser)
    @browser = nil
  end
end

# ─────────────────────────────────────────────────────────────────────────────
AfterStep('@screen') do
  begin
    if @browser.nil? || !@browser.exist?
      puts "Skipping screenshot - browser not available"
      next
    end
    filename = DateTime.now.strftime("%d%b%Y%H%M%S")
    screenshot_path = "C:/Users/lohit.kotian/Documents/Automation/screenshots-cucumber/#{filename}.png"
    FileUtils.mkdir_p(File.dirname(screenshot_path))
    @browser.screenshot.save(screenshot_path)
  rescue => e
    puts "AfterStep screenshot failed: #{e.class} - #{e.message}"
  end
end

# ─────────────────────────────────────────────────────────────────────────────
Around('@multipletimes') do |scenario, block|
  $counter = 0
  $total_times_to_run = 6
  while $counter < $total_times_to_run do
    block.call
    puts "Total times scripts were repeated = #{$counter}"
    $counter += 1
    if $counter < $total_times_to_run
      close_browser(@browser)   # close between iterations
      @browser = open_browser   # fresh browser for next iteration
    end
  end
end

# ─────────────────────────────────────────────────────────────────────────────
Around('@paypal') do |scenario, block|
  ENV['HTTP_PROXY'] = ENV['http_proxy'] = nil
  DataMagic.load_for_scenario(scenario)
  @browser = open_browser
  navigate_to_site(@browser, "https://www.sandbox.paypal.com")
  navigate_to_site(@browser, "https://storefront:Topography21@ci.cottonon.com/AU/")
  setup_browser(@browser)
  begin
    block.call
  ensure
    close_browser(@browser)
    @browser = nil
  end
end

Around('@afterpay') do |scenario, block|
  ENV['HTTP_PROXY'] = ENV['http_proxy'] = nil
  DataMagic.load_for_scenario(scenario)
  @browser = open_browser
  navigate_to_site(@browser, "https://portal.sandbox.afterpay.com/v2")
  navigate_to_site(@browser, "https://storefront:Topography21@ci.cottonon.com/AU/")
  setup_browser(@browser)
  begin
    block.call
  ensure
    close_browser(@browser)
    @browser = nil
  end
end

Around('@zip') do |scenario, block|
  ENV['HTTP_PROXY'] = ENV['http_proxy'] = nil
  DataMagic.load_for_scenario(scenario)
  @browser = open_browser
  navigate_to_site(@browser, "https://account.sandbox.zipmoney.com.au")
  setup_browser(@browser)
  begin
    block.call
  ensure
    close_browser(@browser)
    @browser = nil
  end
end

Around('@laybuy') do |scenario, block|
  ENV['HTTP_PROXY'] = ENV['http_proxy'] = nil
  DataMagic.load_for_scenario(scenario)
  @browser = open_browser
  navigate_to_site(@browser, "https://sandbox-payment.laybuy.com/pay#/")
  setup_browser(@browser)
  begin
    block.call
  ensure
    close_browser(@browser)
    @browser = nil
  end
end

Around('@payflex') do |scenario, block|
  ENV['HTTP_PROXY'] = ENV['http_proxy'] = nil
  DataMagic.load_for_scenario(scenario)
  @browser = open_browser
  navigate_to_site(@browser, "https://checkout.uat.payflex.co.za/")
  setup_browser(@browser)
  begin
    block.call
  ensure
    close_browser(@browser)
    @browser = nil
  end
end

Around('@ipay') do |scenario, block|
  ENV['HTTP_PROXY'] = ENV['http_proxy'] = nil
  DataMagic.load_for_scenario(scenario)
  @browser = open_browser
  navigate_to_site(@browser, "https://i-pay.co.za")
  setup_browser(@browser)
  begin
    block.call
  ensure
    close_browser(@browser)
    @browser = nil
  end
end

Around('@klarna') do |scenario, block|
  ENV['HTTP_PROXY'] = ENV['http_proxy'] = nil
  DataMagic.load_for_scenario(scenario)
  @browser = open_browser
  navigate_to_site(@browser, "https://us.portal.klarna.com/")
  setup_browser(@browser)
  begin
    block.call
  ensure
    close_browser(@browser)
    @browser = nil
  end
end

# ─────────────────────────────────────────────────────────────────────────────
# NOTE: at_exit runs in Ruby `main` object context, not Cucumber World,
# so @browser here is always nil at runtime. Kept as a safety net only.
at_exit do
  # @browser&.close
  # @browser = nil
  system("taskkill /f /im chrome.exe /t > nul 2>&1")
  system("taskkill /f /im chromedriver.exe /t > nul 2>&1")
  sleep 3
end

# ─────────────────────────────────────────────────────────────────────────────
def take_screenshot(scenario)
  return if @browser.nil? || !@browser.exist?

  time = Time.now.strftime("%Y-%m-%d_%H%M")
  opts = { :page_height_limit => 5000 }
  scenario_name = scenario.name.gsub(/[^\w\-]/, ' ')
  screenshot_path = "#{scenario_name}_failure_#{time}"

  begin
    @browser.screenshot.save_stitch("./screenshots/#{screenshot_path}.png", opts)
  rescue Net::ReadTimeout => e
    if !@browser.exist?
      system("taskkill /f /im chrome.exe /t > nul")
      @browser = nil
      puts "Browser died during screenshot: #{e.message}"
    else
      puts "ReadTimeout but browser still alive: #{e.message}"
    end
  rescue Watir::Exception::UnknownObjectException,
      Selenium::WebDriver::Error::NoSuchWindowError,
      Selenium::WebDriver::Error::InvalidSessionIdError => e
    puts "Browser session lost during screenshot: #{e.class} - #{e.message}"
    system("taskkill /f /im chrome.exe /t > nul")
    @browser = nil
  rescue => e
    puts "Screenshot failed unexpectedly: #{e.class} - #{e.message}"
  end
end