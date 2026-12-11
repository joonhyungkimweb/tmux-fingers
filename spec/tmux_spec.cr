require "./spec_helper"
require "../src/tmux"

class ScrollTestTmux < Tmux
  def initialize(@socket : String)
    super(`tmux -V`.split.last)
  end

  def tmux
    Process.quote(["tmux", "-S", @socket])
  end
end

describe Tmux do
  it "returns a semantic version for versions without letters" do
    result = Tmux.tmux_version_to_semver("3.1")
    result.major.should eq 3
    result.minor.should eq 1
    result.patch.should eq 0
  end

  it "returns a semantic version for versions with letters" do
    result = Tmux.tmux_version_to_semver("3.1b")
    result.major.should eq 3
    result.minor.should eq 1
    result.patch.should eq 2
  end

  it "returns a semantic version for versions with letters" do
    result = Tmux.tmux_version_to_semver("3.3a")
    result.major.should eq 3
    result.minor.should eq 3
    result.patch.should eq 1
  end

  it "returns comparable semversions" do
    result = Tmux.tmux_version_to_semver("3.0a") >= Tmux.tmux_version_to_semver("3.1")

    result.should eq false
  end

  it "restores the visible copy-mode rows after swapping a zoomed pane" do
    directory = File.tempname("fingers-scroll", "")
    Dir.mkdir(directory)
    tmux = ScrollTestTmux.new("#{directory}/s")
    rows = (0...150).map { |index| "row-#{index} https://example.com/#{index}" }.join("\\n")
    command = "printf '#{rows}'; exec sleep 30"
    tmux.exec(Process.quote(["-f", "/dev/null", "new-session", "-d", "-x", "60", "-y", "15", command]))
    tmux.exec("set-window-option -g pane-border-status bottom")
    tmux.exec("split-window -dh 'sleep 30'")
    tmux.zoom_pane("%0")

    100.times do
      break if tmux.exec("capture-pane -p -t %0").includes?("row-149")
      sleep 20.milliseconds
    end
    tmux.exec("capture-pane -p -t %0").should contain("row-149")
    tmux.exec("copy-mode -t %0")
    tmux.find_pane_by_id("%0").not_nil!.scroll_position.should eq(0)
    tmux.exec("send-keys -t %0 -N 45 -X scroll-up")

    original = tmux.find_pane_by_id("%0").not_nil!
    original.scroll_position.should eq(45)
    visible = tmux.capture_pane(original, join: false)
    replica = tmux.create_window("replica", "cat", original.pane_width, original.pane_height)
    tmux.set_window_option(replica.window_id, "pane-border-status", "off")
    tmux.resize_window(replica.window_id, original.pane_width, original.pane_height)
    scratch = tmux.find_pane_by_id(replica.pane_id).not_nil!
    {scratch.pane_width, scratch.pane_height}.should eq({original.pane_width, original.pane_height})

    2.times { tmux.swap_panes(replica.pane_id, original.pane_id) }
    tmux.restore_scroll_position(original)
    restored = tmux.find_pane_by_id(original.pane_id).not_nil!
    restored.window_zoomed_flag.should be_true
    restored.scroll_position.should eq(original.scroll_position)
    tmux.capture_pane(restored, join: false).should eq(visible)
  ensure
    tmux.try(&.exec("kill-server"))
    FileUtils.rm_rf(directory) if directory
  end
end
