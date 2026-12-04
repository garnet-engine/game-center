module Garnet::GameCenter
  # Screen corner for Apple's `GKAccessPoint` dashboard widget.
  enum AccessPointLocation
    TopLeading
    TopTrailing
    BottomLeading
    BottomTrailing
  end

  # Game Center dashboard view state.
  enum DashboardState
    Default
    Leaderboards
    Achievements
    Challenges
  end

  # Platform bridge abstraction wrapping `native/game_center.m` on Apple
  # platforms and allowing deterministic in-memory doubles on CI.
  abstract class Bridge
    abstract def authenticated? : Bool
    abstract def underage? : Bool
    abstract def player_id : String
    abstract def display_name : String
    abstract def authenticate : Nil

    abstract def report_achievement(identifier : String, percent : Float64, banner : Bool) : Bool
    abstract def submit_score(board_id : String, score : Int64, context : UInt64) : Bool

    abstract def configure_access_point(active : Bool, location : AccessPointLocation, show_highlights : Bool) : Nil
    abstract def present_dashboard(state : DashboardState) : Bool

    abstract def icloud_available? : Bool
    abstract def icloud_write(slot : String, data : Bytes) : Bool
    abstract def icloud_read(slot : String) : Bytes?
    abstract def icloud_delete(slot : String) : Bool
    abstract def icloud_list : Array(Tuple(String, Int64))
  end

  {% if flag?(:garnet_game_center_native) %}
    @[Link(ldflags: "-framework GameKit -framework Foundation")]
    private lib LibGameCenter
      fun authenticated = garnet_gc_is_authenticated : Bool
      fun underage = garnet_gc_is_underage : Bool
      fun player_id = garnet_gc_player_id(out : UInt8*, capacity : Int32) : Nil
      fun display_name = garnet_gc_display_name(out : UInt8*, capacity : Int32) : Nil
      fun authenticate = garnet_gc_authenticate : Nil
      fun report_achievement = garnet_gc_report_achievement(id : UInt8*, percent : Float64, banner : Bool) : Bool
      fun submit_score = garnet_gc_submit_score(board : UInt8*, score : Int64, context : UInt64) : Bool
      fun set_access_point = garnet_gc_set_access_point(active : Bool, location : Int32, show_highlights : Bool) : Nil
      fun icloud_write = garnet_gc_icloud_write(slot : UInt8*, bytes : UInt8*, length : Int32) : Bool
      fun icloud_read = garnet_gc_icloud_read(slot : UInt8*, out : UInt8*, capacity : Int32) : Int32
      fun icloud_delete = garnet_gc_icloud_delete(slot : UInt8*) : Bool
    end

    # Native Apple GameKit + iCloud bridge backed by `native/game_center.m`.
    class NativeBridge < Bridge
      @known_slots = Set(String).new

      def authenticated? : Bool
        LibGameCenter.authenticated
      end

      def underage? : Bool
        LibGameCenter.underage
      end

      def player_id : String
        read_c_string { |buf, cap| LibGameCenter.player_id(buf, cap) }
      end

      def display_name : String
        read_c_string { |buf, cap| LibGameCenter.display_name(buf, cap) }
      end

      def authenticate : Nil
        LibGameCenter.authenticate
      end

      def report_achievement(identifier : String, percent : Float64, banner : Bool) : Bool
        LibGameCenter.report_achievement(identifier.to_unsafe, percent, banner)
      end

      def submit_score(board_id : String, score : Int64, context : UInt64) : Bool
        LibGameCenter.submit_score(board_id.to_unsafe, score, context)
      end

      def configure_access_point(active : Bool, location : AccessPointLocation, show_highlights : Bool) : Nil
        LibGameCenter.set_access_point(active, location.value, show_highlights)
      end

      def present_dashboard(state : DashboardState) : Bool
        _ = state
        LibGameCenter.authenticated
      end

      def icloud_available? : Bool
        true
      end

      def icloud_write(slot : String, data : Bytes) : Bool
        ok = LibGameCenter.icloud_write(slot.to_unsafe, data.to_unsafe, data.size)
        @known_slots << slot if ok
        ok
      end

      def icloud_read(slot : String) : Bytes?
        len = LibGameCenter.icloud_read(slot.to_unsafe, Pointer(UInt8).null, 0)
        return if len < 0
        buf = Bytes.new(len)
        got = LibGameCenter.icloud_read(slot.to_unsafe, buf.to_unsafe, len)
        got >= 0 ? buf[0, got] : nil
      end

      def icloud_delete(slot : String) : Bool
        @known_slots.delete(slot)
        LibGameCenter.icloud_delete(slot.to_unsafe)
      end

      def icloud_list : Array(Tuple(String, Int64))
        @known_slots.to_a.sort!.compact_map do |slot|
          len = LibGameCenter.icloud_read(slot.to_unsafe, Pointer(UInt8).null, 0)
          {slot, len.to_i64} if len >= 0
        end
      end

      private def read_c_string(& : Pointer(UInt8), Int32 -> Nil) : String
        buf = Bytes.new(256)
        yield buf.to_unsafe, buf.size
        String.new(buf.to_unsafe)
      end
    end
  {% end %}
end
