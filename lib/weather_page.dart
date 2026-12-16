import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_spinkit/flutter_spinkit.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;

// OpenWeatherMap API Key from environment or active default key
const String openWeatherApiKeyEnv = String.fromEnvironment('OPENWEATHER_API_KEY');
const List<String> activeApiKeys = [
  'f00c38e0279b7bc85480c3fe775d518c',
  'bd5e378503939ddaee76f12ad7a97608',
  '1e956461a2096e838b34f7b6059d7b5f',
];

class WeatherPage extends StatefulWidget {
  const WeatherPage({super.key});

  @override
  State<WeatherPage> createState() => _WeatherPageState();
}

class _WeatherPageState extends State<WeatherPage> {
  bool is_loading = true;
  bool hasError = false;
  String errorMessage = '';

  String cityName = '';
  String temperature = '';
  String weatherDescription = '';
  String weatherMain = '';
  String humidity = '';

  @override
  void initState() {
    super.initState();
    loadWeather();
  }

  // Capitalize helper function for weather descriptions
  String _capitalize(String s) {
    if (s.isEmpty) return s;
    return s.split(' ').map((word) {
      if (word.isEmpty) return word;
      return word[0].toUpperCase() + word.substring(1);
    }).join(' ');
  }

  // Dynamic Weather Icon helper
  IconData _getWeatherIcon(String mainCondition) {
    switch (mainCondition.toLowerCase()) {
      case 'clear':
        return Icons.wb_sunny;
      case 'clouds':
        return Icons.wb_cloudy;
      case 'rain':
      case 'drizzle':
        return Icons.grain;
      case 'thunderstorm':
        return Icons.thunderstorm;
      case 'snow':
        return Icons.ac_unit;
      case 'mist':
      case 'fog':
      case 'haze':
        return Icons.cloud_queue;
      default:
        return Icons.cloud;
    }
  }

  // Convert WMO Weather Codes from Open-Meteo to Description
  Map<String, String> _parseWmoCode(int code) {
    if (code == 0) return {'main': 'Clear', 'desc': 'Clear sky'};
    if (code >= 1 && code <= 3) return {'main': 'Clouds', 'desc': 'Partly cloudy'};
    if (code >= 45 && code <= 48) return {'main': 'Fog', 'desc': 'Foggy'};
    if (code >= 51 && code <= 67) return {'main': 'Rain', 'desc': 'Rainy'};
    if (code >= 71 && code <= 77) return {'main': 'Snow', 'desc': 'Snowy'};
    if (code >= 80 && code <= 82) return {'main': 'Rain', 'desc': 'Rain showers'};
    if (code >= 95 && code <= 99) return {'main': 'Thunderstorm', 'desc': 'Thunderstorm'};
    return {'main': 'Clouds', 'desc': 'Cloudy'};
  }

  Future<void> loadWeather() async {
    setState(() {
      is_loading = true;
      hasError = false;
      errorMessage = '';
    });

    double latitude = 39.030989;
    double longitude = -84.466947;
    bool gotUserLocation = false;

    // Step 1: Detect GPS Location via Geolocator
    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (serviceEnabled) {
        LocationPermission permission = await Geolocator.checkPermission();
        if (permission == LocationPermission.denied) {
          permission = await Geolocator.requestPermission();
        }

        if (permission == LocationPermission.whileInUse ||
            permission == LocationPermission.always) {
          final LocationSettings locationSettings = LocationSettings(
            accuracy: LocationAccuracy.low,
            timeLimit: const Duration(seconds: 10),
          );
          Position position = await Geolocator.getCurrentPosition(
            locationSettings: locationSettings,
          );
          latitude = position.latitude;
          longitude = position.longitude;
          gotUserLocation = true;
          debugPrint('Detected Device Location: $latitude, $longitude');
        }
      }
    } catch (e) {
      debugPrint('Location error (using default location coordinates): $e');
    }

    // Step 2: Try OpenWeatherMap API with active keys
    List<String> keysToTry = [];
    if (openWeatherApiKeyEnv.isNotEmpty) {
      keysToTry.add(openWeatherApiKeyEnv);
    }
    keysToTry.addAll(activeApiKeys);

    bool fetchedSuccess = false;

    for (String key in keysToTry) {
      final Uri url = Uri.parse(
        'https://api.openweathermap.org/data/2.5/weather?lat=$latitude&lon=$longitude&appid=$key&units=imperial',
      );

      try {
        http.Response response = await http.get(url).timeout(const Duration(seconds: 10));
        debugPrint('OpenWeatherMap Status Code: ${response.statusCode}');

        if (response.statusCode == 200) {
          var weatherData = jsonDecode(response.body);

          setState(() {
            cityName = weatherData['name'] != null && weatherData['name'].toString().trim().isNotEmpty
                ? weatherData['name']
                : (gotUserLocation ? 'Current Location' : 'Cincinnati');

            var tempVal = weatherData['main']['temp'];
            temperature = '${tempVal is num ? tempVal.round() : tempVal}°F';

            if (weatherData['weather'] != null && weatherData['weather'].isNotEmpty) {
              weatherMain = weatherData['weather'][0]['main'] ?? 'Clouds';
              weatherDescription = _capitalize(weatherData['weather'][0]['description'] ?? 'Cloudy');
            }

            var humVal = weatherData['main']['humidity'];
            humidity = '$humVal%';

            is_loading = false;
          });

          fetchedSuccess = true;
          break;
        }
      } catch (e) {
        debugPrint('OWM Key Exception: $e');
      }
    }

    // Step 3: Failsafe Fallback to Open-Meteo API if OpenWeatherMap fails or rate limits
    if (!fetchedSuccess) {
      try {
        final Uri omUrl = Uri.parse(
          'https://api.open-meteo.com/v1/forecast?latitude=$latitude&longitude=$longitude&current=temperature_2m,relative_humidity_2m,weather_code&temperature_unit=fahrenheit',
        );
        http.Response omResponse = await http.get(omUrl).timeout(const Duration(seconds: 10));

        if (omResponse.statusCode == 200) {
          var omData = jsonDecode(omResponse.body);
          var current = omData['current'];
          var tempVal = current['temperature_2m'];
          var humVal = current['relative_humidity_2m'];
          int wmoCode = current['weather_code'] ?? 0;
          var parsedCond = _parseWmoCode(wmoCode);

          setState(() {
            cityName = gotUserLocation ? 'Current Location' : 'Cincinnati';
            temperature = '${tempVal is num ? tempVal.round() : tempVal}°F';
            weatherMain = parsedCond['main']!;
            weatherDescription = parsedCond['desc']!;
            humidity = '$humVal%';
            is_loading = false;
          });

          fetchedSuccess = true;
        }
      } catch (e) {
        debugPrint('Open-Meteo fallback exception: $e');
      }
    }

    // Step 4: Display Error if both APIs failed
    if (!fetchedSuccess && mounted) {
      setState(() {
        is_loading = false;
        hasError = true;
        errorMessage = 'Unable to fetch real-time weather. Please check your internet connection.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Center(child: Text('Current Weather')),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: loadWeather,
            tooltip: 'Refresh Weather',
          ),
        ],
      ),
      body: is_loading
          ? const Center(
              child: SpinKitDualRing(
                color: Colors.blue,
                size: 60,
              ),
            )
          : hasError
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(20.0),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.error_outline, size: 60, color: Colors.red),
                        const SizedBox(height: 20),
                        Text(
                          errorMessage,
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 16),
                        ),
                        const SizedBox(height: 20),
                        ElevatedButton.icon(
                          onPressed: loadWeather,
                          icon: const Icon(Icons.refresh),
                          label: const Text('Try Again'),
                        ),
                        const SizedBox(height: 10),
                        ElevatedButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('Back to Home'),
                        ),
                      ],
                    ),
                  ),
                )
              : Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        _getWeatherIcon(weatherMain),
                        size: 80,
                        color: Colors.lightBlue,
                      ),
                      const SizedBox(height: 20),
                      Text(
                        cityName,
                        style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w500),
                      ),
                      const SizedBox(height: 20),
                      Text(
                        temperature,
                        style: const TextStyle(
                          fontSize: 48,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        weatherDescription,
                        style: const TextStyle(fontSize: 20),
                      ),
                      const SizedBox(height: 20),
                      Text(
                        'Humidity: $humidity',
                        style: const TextStyle(fontSize: 16),
                      ),
                      const SizedBox(height: 20),
                      ElevatedButton(
                        onPressed: () {
                          debugPrint('back button pressed');
                          Navigator.pop(context);
                        },
                        child: const Text('Back to Home'),
                      ),
                    ],
                  ),
                ),
    );
  }
}
