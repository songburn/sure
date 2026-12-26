# A page as a phone gets it, and a connection that can be lost, for tests of what the page shows
# before the server answers.
module PhoneBrowser
  IPHONE = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Mobile/15E148 Safari/604.1".freeze

  private
    def start_phone(user_agent: nil)
      cdp "Network.enable"
      cdp "Network.setBypassServiceWorker", bypass: true
      cdp "Network.setUserAgentOverride", userAgent: user_agent if user_agent
      cdp "Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: true
    end

    def stop_phone
      online
      # Slowed down by one test, the browser would stay so for the ones after it.
      cdp "Animation.setPlaybackRate", playbackRate: 1
      cdp "Emulation.clearDeviceMetricsOverride"
      cdp "Network.setUserAgentOverride", userAgent: ""
      cdp "Network.setBypassServiceWorker", bypass: false
    end

    def devtools? = page.driver.browser.respond_to?(:execute_cdp)

    def cdp(command, **params) = page.driver.browser.execute_cdp(command, **params)

    def offline = cdp("Network.emulateNetworkConditions", offline: true, latency: 0, downloadThroughput: -1, uploadThroughput: -1)

    def online = cdp("Network.emulateNetworkConditions", offline: false, latency: 0, downloadThroughput: -1, uploadThroughput: -1)

    # iOS lays the keyboard over the page: the visual viewport shrinks, and innerHeight along with it.
    def show_keyboard(height, then_run: nil)
      page.execute_script(<<~JS)
        Object.defineProperty(window.visualViewport, "height", { value: #{height}, configurable: true });
        Object.defineProperty(window, "innerHeight", { value: #{height}, configurable: true });
        window.visualViewport.dispatchEvent(new Event("resize"));
        #{then_run}
      JS
      assert_selector "dialog[data-keyboard]"
    end

    # The keyboard comes at once, and the window has to make its way there from where it was: with the
    # transitions stopped at their start, every row is still in its old place. Then at their end.
    def assert_smooth_keyboard(height)
      before = window_rows
      show_keyboard height, then_run: <<~JS
        window.moving = document.querySelector("dialog[open]").getAnimations({ subtree: true }).filter((a) => a.transitionProperty);
        window.moving.forEach((a) => { a.pause(); a.currentTime = 0; });
      JS
      assert_equal before, window_rows, "jumped as the keyboard came"

      page.execute_script("window.moving.forEach((a) => a.finish())")
      assert_not_equal before, window_rows
      assert_operator window_rows.map(&:sum).max, :<=, height
    end

    # The top and the height of the fields, the tiles, the days and the buttons.
    def window_rows
      find("dialog[open]").evaluate_script(<<~JS)
        [...this.querySelectorAll(".segmented-control, .form-field, .grid-cols-4 > button, [data-phone-entry-target=day], [data-phone-entry-target=otherDay], button[class*='text-base']")]
          .filter((part) => part.checkVisibility({ visibilityProperty: true }))
          .map((part) => { const { top, height } = part.getBoundingClientRect(); return [Math.round(top), Math.round(height)]; })
      JS
    end

    # Until nothing in the window is on its way any more.
    def settled
      assert_eventually { page.evaluate_script("document.querySelector('dialog[open]').getAnimations({ subtree: true }).filter((a) => a.effect.getTiming().iterations !== Infinity && a.playState !== 'finished').length") == 0 }
    end

    def hold_requests
      page.execute_script(<<~JS)
        window.held = [];
        window.holdRequest = (event) => { event.preventDefault(); window.held.push(event.detail.resume); };
        document.addEventListener("turbo:before-fetch-request", window.holdRequest);
      JS
    end

    def release_requests
      page.execute_script(<<~JS)
        document.removeEventListener("turbo:before-fetch-request", window.holdRequest);
        window.held.forEach((resume) => resume());
      JS
    end

    def assert_eventually(timeout: 5)
      deadline = Time.current + timeout
      sleep 0.05 until yield || Time.current > deadline
      assert yield
    end
end
