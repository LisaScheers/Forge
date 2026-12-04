{
  # The TV drops into deep standby after a long time off and then stops
  # answering network power-on. Waking it once a day keeps it reachable.
  nixos.nook.services.home-assistant.config.automation = [
    {
      id = "living_room_tv_daily_wake";
      alias = "Living room TV daily wake";
      mode = "single";
      triggers = [
        {
          trigger = "time";
          at = "04:00:00";
        }
      ];
      # Leave the TV alone if someone is watching it.
      conditions = [
        {
          condition = "state";
          entity_id = "media_player.living_room_tv";
          state = "off";
        }
      ];
      actions = [
        {
          action = "media_player.turn_on";
          target.entity_id = "media_player.living_room_tv";
        }
        {delay.minutes = 2;}
        {
          action = "media_player.turn_off";
          target.entity_id = "media_player.living_room_tv";
        }
      ];
    }
  ];
}
