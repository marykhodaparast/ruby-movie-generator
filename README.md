# Movie Gallery — Ruby Task 5

A Ruby on Rails application that generates deterministic movie data using configurable seeds and locales. It provides a paginated movie table and a responsive movie gallery with infinite scrolling and automatically generated video trailers.

## Features

- Deterministic movie data generation using configurable seeds.
- Locale selection for region-specific movie data.
- Configurable average likes and review counts.
- Movie information including title, actors, year, genre, likes, and reviews.
- Paginated movie table.
- Responsive movie gallery with infinite scrolling.
- Automatic movie trailer generation using FFmpeg.
- Dynamic title overlays on generated video trailers.
- Deterministic trailer selection and caching.
- H.264 video output at 1280×720 resolution.

## Requirements

- Ruby 3.2 or newer.
- Bundler.
- PostgreSQL.
- FFmpeg with H.264 encoding support.
- FFprobe.

Verify that FFmpeg and FFprobe are available:

```bash
ffmpeg -version
ffprobe -version
```

Both commands must be accessible from your system's PATH.

## Setup

Clone the repository:

```bash
git clone YOUR_REPOSITORY_URL
cd ruby-movie-generator
```

Replace `YOUR_REPOSITORY_URL` with the actual repository URL.

Install dependencies:

```bash
bundle install
```

## PostgreSQL Database Configuration

This project uses PostgreSQL.

The default database configuration is:

| Setting | Value |
|---|---|
| Host | localhost |
| Username | inventra |
| Development database | ruby_movie_generator_development |
| Test database | ruby_movie_generator_test |
| Production database | ruby_movie_generator_production |

The PostgreSQL password is read from the `PGPASSWORD` environment variable.

### Configure the database password

Before running Rails commands in a new terminal session, set your local PostgreSQL password:

```bash
export PGPASSWORD='YOUR_LOCAL_POSTGRES_PASSWORD'
```

Replace the placeholder with your actual local password.

**Security:** Never commit your database password or other credentials to GitHub.

### Verify the database connection

```bash
psql -U inventra -d ruby_movie_generator_test -h localhost \
  -c 'SELECT current_user, current_database();'
```

The expected result should show:

- Current user: `inventra`
- Current database: `ruby_movie_generator_test`

The application currently generates movie data dynamically and does not store individual movie records in PostgreSQL.

## Run the application

Start the Rails development server:

```bash
bin/rails server
```

Open:

http://localhost:3000

Press `Ctrl + C` to stop the server.

## Run tests

Run the complete test suite:

```bash
bin/rails test
```

Check available routes:

```bash
bin/rails routes
```

## Main routes

| Route | Description |
|---|---|
| `/` | Main movie page with controls and paginated movie table. |
| `/movies/gallery` | Gallery endpoint used to load additional movie cards. |

## Movie Generation Controls

The application accepts the following query parameters:

| Parameter | Purpose |
|---|---|
| `locale` | Selects the locale used for generated movie data. |
| `seed` | Controls reproducible movie generation. |
| `likes` | Configures the average likes value. |
| `reviews` | Configures the number of reviews. |
| `page` | Selects the table page or gallery batch. |

Example:

```text
http://localhost:3000/?locale=en-US&seed=123456789&likes=5&reviews=3
```

Using the same seed and settings reproduces the same movie dataset.

## Video Trailer Generation

The application generates movie trailers dynamically using FFmpeg.

### Source videos

Source video files are stored in:

```text
public/trailer_sources/
```

The generator selects a source video deterministically based on the configured seed and movie index.

### Generated trailers

Generated video files are saved in:

```text
public/generated_trailers/
```

Each trailer:

- Has a deterministic filename.
- Uses a selected source video.
- Has a duration of 5–8 seconds.
- Displays the movie title as a text overlay.
- Is encoded using H.264.
- Has a resolution of 1280×720.
- Is validated using FFprobe before being accepted.

Generated trailer files are cached to avoid unnecessary regeneration.

The generated video directory is excluded from Git, while the source videos are included in the repository.

### Required video assets

The project uses the following assets:

- Source videos: `public/trailer_sources/`
- Font: `public/fonts/DejaVuSans-Bold.ttf`
- Generated videos: `public/generated_trailers/`

## Project Structure

```text
app/
  controllers/
    movies_controller.rb
  services/
    movie_generator.rb
    trailer_generator.rb
  views/
    movies/

config/
  database.yml
  movie_data.yml

public/
  fonts/
  generated_trailers/
  trailer_sources/

test/
  services/
```

## Data and Storage

Movie data is generated dynamically and is not stored as individual movie records in the database.

The movie generator is located in:

```text
app/services/movie_generator.rb
```

Movie data configuration is located in:

```text
config/movie_data.yml
```

Trailer generation is implemented in:

```text
app/services/trailer_generator.rb
```

## Submission Checklist

- [x] Deterministic movie data generation.
- [x] Locale and seed support.
- [x] Configurable likes and reviews.
- [x] Paginated movie table.
- [x] Movie gallery.
- [x] Infinite scrolling.
- [x] Real video trailer generation using FFmpeg.
- [x] Dynamic movie title overlays.
- [x] Trailer validation using FFprobe.
- [x] Trailer caching.
- [x] Source video optimization.
- [x] Automated tests.

- [ ] Final application review.
- [ ] Verify the complete application in the deployed environment.
- [ ] Record the project demonstration.
- [ ] Submit the Git repository URL and deployed application URL.