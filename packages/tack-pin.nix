# A pin's entry in .tack/pins.lock.json, so a package version follows its pin:
# tag pins record `version`, and repository pins record `rev` and
# `lastModified`, which this also gives as `date` (YYYY-MM-DD, UTC).
name: let
  pin = (builtins.fromJSON (builtins.readFile ../.tack/pins.lock.json)).${name};
  # Unix days to a proleptic Gregorian date (Howard Hinnant's civil_from_days).
  days = pin.lastModified / 86400 + 719468;
  era = days / 146097;
  dayOfEra = days - era * 146097;
  yearOfEra = (dayOfEra - dayOfEra / 1460 + dayOfEra / 36524 - dayOfEra / 146096) / 365;
  dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100);
  marchMonth = (5 * dayOfYear + 2) / 153;
  day = dayOfYear - (153 * marchMonth + 2) / 5 + 1;
  month =
    if marchMonth < 10
    then marchMonth + 3
    else marchMonth - 9;
  year =
    yearOfEra
    + era * 400
    + (
      if month <= 2
      then 1
      else 0
    );
  pad = n:
    if n < 10
    then "0${toString n}"
    else toString n;
in
  pin // {date = "${toString year}-${pad month}-${pad day}";}
