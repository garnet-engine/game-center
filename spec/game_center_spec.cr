require "spec"
require "../src/garnet-game-center"

private class FakeGameCenterBridge < Garnet::GameCenter::Bridge
  property? authenticated : Bool = false
  property? underage : Bool = false
  property fake_id = "G:12345678"
  property fake_name = "ApplePlayer"
  getter reported = {} of String => Float64
  getter submitted_scores = [] of Tuple(String, Int64, UInt64)
  getter access_point_state = {false, Garnet::GameCenter::AccessPointLocation::TopLeading, false}
  getter icloud = {} of String => Bytes

  def player_id : String
    @fake_id
  end

  def display_name : String
    @fake_name
  end

  def authenticate : Nil
    @authenticated = true
  end

  def report_achievement(identifier : String, percent : Float64, banner : Bool) : Bool
    _ = banner
    @reported[identifier] = percent
    true
  end

  def submit_score(board_id : String, score : Int64, context : UInt64) : Bool
    @submitted_scores << {board_id, score, context}
    true
  end

  def configure_access_point(active : Bool, location : Garnet::GameCenter::AccessPointLocation, show_highlights : Bool) : Nil
    @access_point_state = {active, location, show_highlights}
  end

  def present_dashboard(state : Garnet::GameCenter::DashboardState) : Bool
    _ = state
    @authenticated
  end

  def icloud_available? : Bool
    true
  end

  def icloud_write(slot : String, data : Bytes) : Bool
    @icloud[slot] = data.dup
    true
  end

  def icloud_read(slot : String) : Bytes?
    @icloud[slot]?.try(&.dup)
  end

  def icloud_delete(slot : String) : Bool
    !@icloud.delete(slot).nil?
  end

  def icloud_list : Array(Tuple(String, Int64))
    @icloud.map { |slot, data| {slot, data.size.to_i64} }
  end
end

describe "Garnet::GameCenter backend" do
  it "authenticates, reports progress/achievements, submits scores, manages access point, and syncs iCloud saves" do
    bridge = FakeGameCenterBridge.new
    manifest = Garnet::Services::ServiceManifest.new(
      achievements: {"first_win" => {"game_center" => "com.garnet.ach.first_win"}},
      leaderboards: {"high_score" => {"game_center" => "com.garnet.lb.high_score"}}
    )
    backend = Garnet::GameCenter::Backend.new(bridge)
    client = Garnet::Services::Client.new(backend, manifest)

    user = client.sign_in.value!
    user.id.to_s.should eq("game_center:G:12345678")
    user.display_name.should eq("ApplePlayer")

    client.set_achievement_progress("first_win", 65_f32).value!.should be_true
    bridge.reported["com.garnet.ach.first_win"].should be_close(65.0, 1e-6)
    client.unlock_achievement("first_win").value!.should be_true
    bridge.reported["com.garnet.ach.first_win"].should be_close(100.0, 1e-6)

    client.submit_score("high_score", 4200_i64, context: Bytes[1_u8, 2_u8]).value!.should be_true
    bridge.submitted_scores.first.should eq({"com.garnet.lb.high_score", 4200_i64, 0x0201_u64})
    client.fetch_scores("high_score").value!.first.score.should eq(4200_i64)

    backend.show_access_point(Garnet::GameCenter::AccessPointLocation::TopTrailing, show_highlights: true)
    bridge.access_point_state.should eq({true, Garnet::GameCenter::AccessPointLocation::TopTrailing, true})
    backend.present_dashboard(Garnet::GameCenter::DashboardState::Achievements).should be_true

    client.cloud_write("main", "icloud-bytes".to_slice).completed?.should be_true
    String.new(client.cloud_read("main").value!).should eq("icloud-bytes")
    client.cloud_delete("main").value!.should be_true

    events = client.drain_events
    events.any? { |event| event.is_a?(Garnet::Services::AchievementUnlocked) && event.id == "first_win" }.should be_true
    events.any?(Garnet::Services::OverlayToggled).should be_true
  end
end
