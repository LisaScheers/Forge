{
  # The TV drops into deep standby after a long time off and then stops
  # answering network power-on. Waking it once a day keeps it reachable.
  flake.modules.nixos.nook-local.services.home-assistant.config.automation = [
    {
      id = "bedroom_tv_daily_wake";
      alias = "Bedroom TV daily wake";
      mode = "single";
      triggers = [
        {
          trigger = "time";
          at = "12:00:00";
        }
      ];
      # Leave the TV alone if someone is watching it.
      conditions = [
        {
          condition = "state";
          entity_id = "media_player.bedroom_tv";
          state = "off";
        }
      ];
      actions = [
        {
          action = "media_player.turn_on";
          target.entity_id = "media_player.bedroom_tv";
        }
        {delay.minutes = 2;}
        {
          action = "media_player.turn_off";
          target.entity_id = "media_player.bedroom_tv";
        }
      ];
    }
  ];
}
