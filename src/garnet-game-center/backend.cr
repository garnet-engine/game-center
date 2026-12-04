require "garnet-services"
require "./bridge"

module Garnet::GameCenter
  # Apple Game Center + iCloud provider implementing `Garnet::Services::Backend`.
  class Backend < Garnet::Services::Backend
    PROVIDER = "game_center"

    CAPS = Garnet::Services::Capabilities.new(
      achievements: true,
      stats: false,
      leaderboards: true,
      cloud_storage: true,
      rich_presence: false,
      invites: true,
      entitlements: false,
      virtual_keyboard: false,
      text_filter: false,
      multi_user: false,
      overlay: true
    )

    getter bridge : Bridge
    @events = [] of Garnet::Services::ServiceEvent
    @achievements = {} of String => Garnet::Services::AchievementState
    @boards = {} of String => Array(Garnet::Services::LeaderboardEntry)

    def initialize(@bridge : Bridge)
    end

    def provider_name : String
      PROVIDER
    end

    def capabilities : Garnet::Services::Capabilities
      CAPS
    end

    def underage? : Bool
      @bridge.underage?
    end

    def icloud_available? : Bool
      @bridge.icloud_available?
    end

    def show_access_point(location : AccessPointLocation = AccessPointLocation::TopLeading, *,
                          show_highlights : Bool = true) : Nil
      @bridge.configure_access_point(true, location, show_highlights)
    end

    def hide_access_point : Nil
      @bridge.configure_access_point(false, AccessPointLocation::TopLeading, false)
    end

    def present_dashboard(state : DashboardState = DashboardState::Default) : Bool
      shown = @bridge.present_dashboard(state)
      @events << Garnet::Services::OverlayToggled.new(true) if shown
      shown
    end

    def tick(dt : Float32) : Nil
      _ = dt
    end

    def drain_events : Array(Garnet::Services::ServiceEvent)
      drained = @events.dup
      @events.clear
      drained
    end

    def local_users : Array(Garnet::Services::LocalUser)
      return [] of Garnet::Services::LocalUser unless @bridge.authenticated?
      pid = @bridge.player_id
      return [] of Garnet::Services::LocalUser if pid.empty?
      name = @bridge.display_name
      name = "GameCenterPlayer" if name.empty?
      [Garnet::Services::LocalUser.new(0, Garnet::Services::UserId.new(PROVIDER, pid), name, true, 0)]
    end

    def sign_in(user_index : Int32 = 0) : Garnet::Services::ServiceRequest(Garnet::Services::LocalUser)
      _ = user_index
      @bridge.authenticate
      if user = primary_user
        @events << Garnet::Services::UserChanged.new(user)
        Garnet::Services::ServiceRequest(Garnet::Services::LocalUser).completed(user)
      else
        Garnet::Services::ServiceRequest(Garnet::Services::LocalUser).failed(:not_signed_in, "Game Center player is not authenticated")
      end
    end

    def unlock_achievement(native_id : String, user : Garnet::Services::LocalUser? = nil) : Garnet::Services::ServiceRequest(Bool)
      set_achievement_progress(native_id, 100_f32, user)
    end

    def set_achievement_progress(native_id : String, percent : Float32,
                                 user : Garnet::Services::LocalUser? = nil) : Garnet::Services::ServiceRequest(Bool)
      clamped = percent.clamp(0_f32, 100_f32)
      ok = @bridge.report_achievement(native_id, clamped.to_f64, clamped >= 100_f32)
      if ok
        unlocked = clamped >= 100_f32
        was_unlocked = @achievements[native_id]?.try(&.unlocked?) || false
        @achievements[native_id] = Garnet::Services::AchievementState.new(native_id, unlocked || was_unlocked, clamped, unlocked ? Time.utc : nil)
        if unlocked && !was_unlocked && (resolved = user || primary_user)
          @events << Garnet::Services::AchievementUnlocked.new(native_id, resolved)
        end
      end
      Garnet::Services::ServiceRequest(Bool).completed(ok)
    end

    def increment_stat(native_id : String, delta : Int64, user : Garnet::Services::LocalUser? = nil) : Garnet::Services::ServiceRequest(Int64)
      _ = {native_id, delta, user}
      Garnet::Services::ServiceRequest(Int64).failed(:unsupported, "Game Center does not provide standalone stats")
    end

    def query_achievements(user : Garnet::Services::LocalUser? = nil) : Garnet::Services::ServiceRequest(Array(Garnet::Services::AchievementState))
      _ = user
      Garnet::Services::ServiceRequest(Array(Garnet::Services::AchievementState)).completed(@achievements.values.sort_by!(&.id))
    end

    def submit_score(native_board : String, score : Int64, context : Bytes? = nil,
                     user : Garnet::Services::LocalUser? = nil) : Garnet::Services::ServiceRequest(Bool)
      ctx_u64 = encode_context(context)
      ok = @bridge.submit_score(native_board, score, ctx_u64)
      if ok && (resolved = user || primary_user)
        entries = (@boards[native_board] ||= [] of Garnet::Services::LeaderboardEntry)
        entries.reject! { |entry| entry.user_id == resolved.id }
        entries << Garnet::Services::LeaderboardEntry.new(1, resolved.id, resolved.display_name, score, context)
        entries.sort_by! { |entry| -entry.score }
        @boards[native_board] = entries.map_with_index do |entry, idx|
          Garnet::Services::LeaderboardEntry.new(idx + 1, entry.user_id, entry.display_name, entry.score, entry.context)
        end
      end
      Garnet::Services::ServiceRequest(Bool).completed(ok)
    end

    def fetch_scores(native_board : String, scope : Garnet::Services::LeaderboardScope = Garnet::Services::LeaderboardScope::Global,
                     range_start : Int32 = 1, range_count : Int32 = 25,
                     user : Garnet::Services::LocalUser? = nil) : Garnet::Services::ServiceRequest(Array(Garnet::Services::LeaderboardEntry))
      _ = {scope, user}
      entries = @boards[native_board]? || [] of Garnet::Services::LeaderboardEntry
      start = {range_start - 1, 0}.max
      slice = start < entries.size ? entries[start, range_count] : [] of Garnet::Services::LeaderboardEntry
      Garnet::Services::ServiceRequest(Array(Garnet::Services::LeaderboardEntry)).completed(slice)
    end

    def cloud_write(slot : String, data : Bytes, user : Garnet::Services::LocalUser? = nil) : Garnet::Services::ServiceRequest(Garnet::Services::SaveSlotInfo)
      _ = user
      if @bridge.icloud_write(slot, data)
        Garnet::Services::ServiceRequest(Garnet::Services::SaveSlotInfo).completed(
          Garnet::Services::SaveSlotInfo.new(slot, data.size.to_i64, Time.utc)
        )
      else
        Garnet::Services::ServiceRequest(Garnet::Services::SaveSlotInfo).failed(:io_error, "iCloud write failed for #{slot.inspect}")
      end
    end

    def cloud_read(slot : String, user : Garnet::Services::LocalUser? = nil) : Garnet::Services::ServiceRequest(Bytes)
      _ = user
      if data = @bridge.icloud_read(slot)
        Garnet::Services::ServiceRequest(Bytes).completed(data)
      else
        Garnet::Services::ServiceRequest(Bytes).failed(:not_found, "iCloud save slot #{slot.inspect} not found")
      end
    end

    def cloud_delete(slot : String, user : Garnet::Services::LocalUser? = nil) : Garnet::Services::ServiceRequest(Bool)
      _ = user
      Garnet::Services::ServiceRequest(Bool).completed(@bridge.icloud_delete(slot))
    end

    def cloud_list(user : Garnet::Services::LocalUser? = nil) : Garnet::Services::ServiceRequest(Array(Garnet::Services::SaveSlotInfo))
      _ = user
      now = Time.utc
      list = @bridge.icloud_list.map { |(slot, size)| Garnet::Services::SaveSlotInfo.new(slot, size, now) }
      Garnet::Services::ServiceRequest(Array(Garnet::Services::SaveSlotInfo)).completed(list)
    end

    def set_presence(key : String, tokens : Hash(String, String) = {} of String => String,
                     user : Garnet::Services::LocalUser? = nil) : Nil
      _ = {key, tokens, user}
    end

    def clear_presence(user : Garnet::Services::LocalUser? = nil) : Nil
      _ = user
    end

    def owns_entitlement?(native_id : String, user : Garnet::Services::LocalUser? = nil) : Bool
      _ = {native_id, user}
      false
    end

    def request_text_input(options : Garnet::Services::TextInputOptions = Garnet::Services::TextInputOptions.new,
                           user : Garnet::Services::LocalUser? = nil) : Garnet::Services::ServiceRequest(Garnet::Services::TextInputResult)
      _ = {options, user}
      Garnet::Services::ServiceRequest(Garnet::Services::TextInputResult).failed(:unsupported, "Use native AppKit/UIKit text input")
    end

    def filter_text(text : String, user : Garnet::Services::LocalUser? = nil) : String
      _ = user
      text
    end

    private def encode_context(context : Bytes?) : UInt64
      return 0_u64 unless context
      val = 0_u64
      {context.size, 8}.min.times do |idx|
        val |= context[idx].to_u64 << (idx * 8)
      end
      val
    end
  end
end
