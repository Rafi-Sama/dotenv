#!/bin/bash

# Fetch weather data in JSON format from wttr.in
  weather_data=$(curl -fsS --max-time 4 "https://wttr.in?format=j1" 2>/dev/null)

if [[ -z $weather_data ]]; then
  # Fallback to standard omarchy-weather-icon if connection fails
  icon=$(omarchy-weather-icon 2>/dev/null)
  if [[ -n $icon ]]; then
    printf '{"text":"%s"}\n' "$icon"
  else
    printf '{"text":"","class":"unavailable"}\n'
  fi
  exit 0
fi

# Extract weather code, temperature, sunrise, and sunset
weather_code=$(echo "$weather_data" | jq -r '.current_condition[0].weatherCode' 2>/dev/null)
temp=$(echo "$weather_data" | jq -r '.current_condition[0].temp_C' 2>/dev/null)
sunrise=$(echo "$weather_data" | jq -r '.weather[0].astronomy[0].sunrise' 2>/dev/null)
sunset=$(echo "$weather_data" | jq -r '.weather[0].astronomy[0].sunset' 2>/dev/null)

if [[ -z $weather_code || -z $temp ]]; then
  printf '{"text":"","class":"unavailable"}\n'
  exit 0
fi

# Determine night or day for accurate icon selection
now_epoch=$(date +%s)
sunrise_epoch=$(date -d "today $sunrise" +%s 2>/dev/null || echo 0)
sunset_epoch=$(date -d "today $sunset" +%s 2>/dev/null || echo 0)

if (( sunrise_epoch > 0 && sunset_epoch > 0 && (now_epoch < sunrise_epoch || now_epoch >= sunset_epoch) )); then
  night=true
else
  night=false
fi

# Select weather icon based on wttr.in code
case $weather_code in
  113) [[ $night == "true" ]] && icon="" || icon="" ;;
  116) [[ $night == "true" ]] && icon="" || icon="" ;;
  119|122) icon="" ;;
  143|248|260) icon="" ;;
  176|263|266|293|296|353) [[ $night == "true" ]] && icon="" || icon="" ;;
  179|227|230|323|326|368) [[ $night == "true" ]] && icon="" || icon="" ;;
  182|185|281|284|311|314|317|320|350|362|365|374|377) icon="" ;;
  200|386|389|392|395) icon="" ;;
  299|302|305|308|356|359) icon="" ;;
  329|332|335|338|371) icon="" ;;
  *) icon="" ;;
esac

# Extract location, country, and region for tooltip
location=$(echo "$weather_data" | jq -r '.nearest_area[0].areaName[0].value // "" | sub("^\\s+|\\s+$"; "")' 2>/dev/null)
country=$(echo "$weather_data" | jq -r '.nearest_area[0].country[0].value // "" | sub("^\\s+|\\s+$"; "")' 2>/dev/null)
region=$(echo "$weather_data" | jq -r '.nearest_area[0].region[0].value // "" | sub("^\\s+|\\s+$"; "")' 2>/dev/null)

# Check if current location or region is inside Dhaka division/city
loc_lower=$(echo "$location $region" | tr '[:upper:]' '[:lower:]')
if [[ $loc_lower == *"dhaka"* || $loc_lower == *"tejgaon"* || $loc_lower == *"gulshan"* || $loc_lower == *"banani"* || $loc_lower == *"dhanmondi"* ]]; then
  in_dhaka=true
else
  in_dhaka=false
fi

# Construct a clean, minimal tooltip
tooltip_text=""
if [[ -n $location ]]; then
  if [[ -n $country ]]; then
    tooltip_text="$location, $country · $temp°C"
  else
    tooltip_text="$location · $temp°C"
  fi
else
  tooltip_text="$temp°C"
fi

# Append Dhaka temperature if you are traveling outside of Dhaka
if [[ $in_dhaka == "false" ]]; then
  dhaka_temp=$(curl -fsS --max-time 3 "https://wttr.in/Dhaka?format=%t" 2>/dev/null | tr -d '+')
  if [[ -n $dhaka_temp ]]; then
    tooltip_text="$tooltip_text (Dhaka: $dhaka_temp)"
  fi
fi

# Return both icon, temperature, and tooltip formatted for Waybar in a single compact line
jq -c -n \
  --arg text " $icon $temp°C" \
  --arg tooltip "$tooltip_text" \
  '{"text": $text, "tooltip": $tooltip}'
