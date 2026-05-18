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

# Return both icon and temperature formatted for Waybar
printf '{"text":"%s  %s°C"}\n' "$icon" "$temp"
