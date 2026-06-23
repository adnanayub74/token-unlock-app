# Token Unlock App

Token Unlock App is a Flutter and FastAPI based crypto market tracking application designed to monitor token unlock events, upcoming unlock schedules, market data, token charts, watchlists, and crypto news in one place.

The purpose of this project is to help crypto traders, researchers, and market analysts understand when large token unlocks are happening and how those unlocks may affect market attention, circulating supply, price movement, and trading decisions.

This project was built as a full-stack application with a Flutter frontend and a FastAPI backend. The backend handles token data, unlock schedules, market information, chart data, news, and API responses, while the Flutter app provides a clean mobile interface for browsing, searching, sorting, and tracking tokens.

## Project Purpose

In the crypto market, token unlocks can create important supply changes. When a large amount of locked tokens becomes available, it may affect market sentiment, liquidity, volatility, and investor behavior.

Most traders check token unlock information manually from different websites. This app was created to solve that problem by bringing important token unlock information into one mobile application.

The main goals of this project are:

* Track upcoming token unlock events
* Show token unlock percentage and unlock value
* Display token market information
* Provide searchable and sortable token lists
* Show token price charts
* Provide a calendar view for upcoming unlocks
* Allow users to create a personal watchlist
* Show crypto news and market sentiment data
* Build a fast and mobile-friendly crypto research tool

## Key Features

### Token Unlock Tracking

The app tracks token unlock events and displays important information such as:

* Token name
* Token symbol
* Token rank
* Unlock date
* Unlock value
* Unlock percentage
* Market cap
* Fully diluted valuation
* Circulating supply related information
* Upcoming unlock schedule

This helps users quickly understand which tokens have important unlock events coming soon.

### Token List with Pagination

The app supports a paginated token list so that the data loads smoothly instead of loading everything at once.

Features include:

* Initial token loading
* Infinite scroll / load more behavior
* Fast list performance
* Background refresh support
* Clean token cards for quick reading

### Search Functionality

Users can search tokens by name or symbol. This makes it easier to quickly find a specific token instead of manually scrolling through the full list.

### Sorting Options

The token list can be sorted using multiple useful filters, including:

* Rank
* Unlock value
* Next unlock date
* 24-hour price change
* Percentage unlocking

These sorting options help users identify the most important unlocks and highest-impact tokens.

### Token Detail Page

Each token has a detail view where users can see deeper information about the selected token.

The detail page can include:

* Token overview
* Price movement
* Unlock schedule
* Market statistics
* Chart data
* Unlock percentage
* Token supply related information

### Token Charts

The app includes token price charts using market chart data. Charts help users visually understand recent token price movement before or after unlock events.

Supported chart views may include:

* 1 day
* 7 days
* 30 days
* 90 days
* 1 year

Chart data is fetched from market data sources and cached by the backend to improve speed and reduce unnecessary API calls.

### Calendar View

The calendar section helps users see upcoming token unlocks in a time-based view.

The app focuses on practical unlock windows such as:

* Today
* Next 7 days
* Next 30 days

This allows users to quickly check near-term unlock events that may matter for trading or research.

### Watchlist

The watchlist feature allows users to save tokens they want to track more closely.

This is useful for:

* Monitoring favorite tokens
* Tracking high-risk unlocks
* Following upcoming unlock events
* Creating a personal crypto research list

### Fear and Greed / Market Sentiment

The backend includes support for market sentiment data such as Fear and Greed information. This helps users understand the broader crypto market mood while reviewing token unlocks.

### Crypto News

The app includes a crypto news section so users can stay updated with important market developments while analyzing token unlock data.

### Backend Caching

The FastAPI backend uses caching logic to improve performance and reduce repeated API calls.

Caching is useful for:

* Faster dashboard loading
* Faster chart responses
* Lower API pressure
* Better mobile app performance
* More stable user experience

## Technology Stack

### Frontend

* Flutter
* Dart
* Material UI
* SharedPreferences
* Cached network images
* URL launcher

### Backend

* Python
* FastAPI
* Uvicorn
* Requests
* JSON data handling
* API caching

### Market Data Sources

The backend is designed to work with crypto market data sources such as:

* CoinMarketCap ranking data
* CoinGecko market chart data
* Crypto news sources
* Fear and Greed / sentiment data

## Project Structure

```text
token-unlock-app/
│
├── token_unlock_app/        # Flutter mobile application
│   ├── lib/                 # Main Flutter source code
│   ├── android/             # Android project files
│   ├── ios/                 # iOS project files
│   ├── web/                 # Web build support
│   ├── windows/             # Windows desktop support
│   └── pubspec.yaml         # Flutter dependencies
│
├── app.py                   # FastAPI backend application
├── main.dart                # Dart source file / app reference file
├── requirements.txt         # Python backend dependencies
├── .gitignore               # Ignored private/local files
└── README.md                # Project documentation
```

## Private Data Notice

The public GitHub version does not include the private manual token dataset.

The following folders and files are intentionally excluded from the repository:

```text
manual_tokens/
.env
cache/
app_user_data/
__pycache__/
backend.log
```

This is done to protect private work, API keys, local cache, and internal token data.

To run the full project with complete unlock data, the backend must be connected to valid token data sources or a private dataset must be added locally.

## Backend Setup

### 1. Clone the Repository

```bash
git clone https://github.com/adnanayub74/token-unlock-app.git
cd token-unlock-app
```

### 2. Create Python Virtual Environment

```bash
python -m venv venv
```

Activate it on Windows:

```bash
venv\Scripts\activate
```

Activate it on macOS/Linux:

```bash
source venv/bin/activate
```

### 3. Install Backend Requirements

```bash
pip install -r requirements.txt
```

### 4. Add Environment Variables

Create a `.env` file locally if your backend requires API keys or private configuration.

Example:

```text
CMC_API_KEY=your_api_key_here
COINGECKO_API_KEY=your_api_key_here
```

Do not upload `.env` to GitHub.

### 5. Run FastAPI Backend

```bash
uvicorn app:app --reload --host 0.0.0.0 --port 8000
```

The backend will run on:

```text
http://127.0.0.1:8000
```

## Flutter App Setup

### 1. Go to Flutter App Folder

```bash
cd token_unlock_app
```

### 2. Install Flutter Packages

```bash
flutter pub get
```

### 3. Run the App

For Chrome:

```bash
flutter run -d chrome
```

For Android emulator:

```bash
flutter run
```

### 4. Build APK

```bash
flutter build apk --release
```

The APK will be generated inside:

```text
token_unlock_app/build/app/outputs/flutter-apk/
```

## Main Backend API Endpoints

The backend is designed to provide endpoints similar to:

```text
/api/v1/coins
/api/v1/coins/{id}
/api/v1/unlocks
/api/v1/fear-greed
/api/v1/news
```

### Coins Endpoint

Used for loading token list data with pagination, search, and sorting.

Example:

```text
/api/v1/coins?page=1&limit=10
```

### Token Detail Endpoint

Used for loading a specific token detail page.

Example:

```text
/api/v1/coins/bitcoin
```

### Unlock Calendar Endpoint

Used for loading unlock events by date or time window.

Example:

```text
/api/v1/unlocks?date=2026-06-23
```

### Fear and Greed Endpoint

Used for loading latest crypto market sentiment.

```text
/api/v1/fear-greed
```

### News Endpoint

Used for loading crypto market news.

```text
/api/v1/news
```

## Use Cases

This app can be useful for:

* Crypto traders tracking upcoming unlocks
* Researchers studying supply events
* Analysts monitoring token risk
* Investors reviewing unlock pressure
* Content creators preparing crypto market updates
* Developers learning full-stack Flutter and FastAPI integration

## Why Token Unlocks Matter

Token unlocks are important because they can increase circulating supply. When more tokens become available, market participants may expect selling pressure, increased volatility, or changes in sentiment.

However, token unlocks do not always cause price drops. The actual market reaction depends on:

* Size of unlock
* Market condition
* Token demand
* Holder behavior
* Liquidity
* News environment
* Overall crypto sentiment

This app helps users organize this information so they can make better research-based observations.

## Current Status

The project currently includes:

* Flutter frontend
* FastAPI backend
* Token list screen
* Token detail structure
* Search functionality
* Sorting functionality
* Unlock calendar logic
* Watchlist support
* Chart integration
* News support
* Fear and Greed support
* Backend caching logic

The private manual token dataset is not included in the public repository.

## Future Improvements

Possible future improvements include:

* User login system
* Cloud database integration
* Push notifications for major unlocks
* Advanced unlock risk score
* AI-based token unlock impact prediction
* More chart indicators
* Better dashboard filters
* Portfolio-based unlock alerts
* Admin panel for managing token data
* Public API documentation
* Deployment with Docker
* Web dashboard version

## Disclaimer

This project is for educational, research, and market analysis purposes only.

It does not provide financial advice, investment advice, or trading recommendations. Crypto markets are volatile, and users should always do their own research before making any financial decision.

## Developer

Developed by Adnan Ayub.

This project demonstrates full-stack mobile app development using Flutter and FastAPI, with real-world crypto market data handling, token unlock tracking, API integration, backend caching, and mobile UI development.
