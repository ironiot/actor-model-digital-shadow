package main

import (
	"context"
	"errors"
	"flag"
	"fmt"
	"io"
	"log"
	"net/http"
	"net/url"
	"os"
	"os/signal"
	"syscall"
	"time"

	"github.com/MobilityData/gtfs-realtime-bindings/golang/gtfs"
	"github.com/jackc/pgx/v5/pgxpool"
	"google.golang.org/protobuf/proto"
)

const (
	tripUpdatesURL = "https://gtfsapi.translink.ca/v3/gtfsrealtime?apikey="
	positionsURL   = "https://gtfsapi.translink.ca/v3/gtfsposition?apikey="
)

var errBudgetSpent = errors.New("request budget for the last 24h is spent, skipping")

// fetch downloads one feed's raw payload.
func fetch(ctx context.Context, client *http.Client, feedURL string) ([]byte, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, feedURL, nil)
	if err != nil {
		return nil, errors.New("bad feed URL")
	}
	resp, err := client.Do(req)
	if err != nil {
		// url.Error includes the URL, which contains the API key.
		var ue *url.Error
		if errors.As(err, &ue) {
			err = ue.Err
		}
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("status %s", resp.Status)
	}
	return io.ReadAll(resp.Body)
}

type poller struct {
	client *http.Client
	db     *pgxpool.Pool
	key    string
	budget *budget
	rec    *recorder // nil when not recording

	positions bool // also poll the vehicle positions feed

	// Header timestamps of the last feeds written, to skip unchanged feeds.
	posStamp, tripStamp uint64
	lastDelays          map[stopKey]delay
}

// getFeed spends one request from the budget to fetch a feed, records the raw
// payload if recording is on, and decodes it.
func (p *poller) getFeed(ctx context.Context, name, baseURL string) (*gtfs.FeedMessage, error) {
	// A failed request may still count against the quota, so take first.
	if !p.budget.take(time.Now()) {
		return nil, errBudgetSpent
	}
	body, err := fetch(ctx, p.client, baseURL+p.key)
	if err != nil {
		return nil, err
	}
	// Record before decoding, so malformed payloads are kept for replay too.
	if p.rec != nil {
		if err := p.rec.save(name, time.Now(), body); err != nil {
			log.Printf("%s: record: %v", name, err)
		}
	}
	feed := &gtfs.FeedMessage{}
	if err := proto.Unmarshal(body, feed); err != nil {
		return nil, err
	}
	return feed, nil
}

func (p *poller) poll(ctx context.Context) {
	if p.positions {
		p.pollPositions(ctx)
	}

	trips, err := p.getFeed(ctx, "trip_updates", tripUpdatesURL)
	if err != nil {
		log.Print("trip updates: ", err)
	} else if ts := trips.GetHeader().GetTimestamp(); ts != 0 && ts == p.tripStamp {
		log.Print("trip updates: feed unchanged")
	} else if seen, n, err := writeDelays(ctx, p.db, trips, p.lastDelays); err != nil {
		log.Print("trip updates: write: ", err)
	} else {
		p.tripStamp, p.lastDelays = ts, seen
		log.Printf("trip updates: %d trips, %d changed predictions", len(trips.GetEntity()), n)
	}
}

func (p *poller) pollPositions(ctx context.Context) {
	pos, err := p.getFeed(ctx, "positions", positionsURL)
	if err != nil {
		log.Print("vehicle positions: ", err)
	} else if ts := pos.GetHeader().GetTimestamp(); ts != 0 && ts == p.posStamp {
		log.Print("vehicle positions: feed unchanged")
	} else if n, err := writePositions(ctx, p.db, pos); err != nil {
		log.Print("vehicle positions: write: ", err)
	} else {
		p.posStamp = ts
		log.Printf("vehicle positions: %d vehicles, %d new rows", len(pos.GetEntity()), n)
	}
}

func main() {
	// The defaults match the Elixir realtime fetcher: trip updates only, every
	// 2 minutes, which is 720 requests a day.
	interval := flag.Duration("interval", 2*time.Minute,
		"how often to poll; each poll sends 1 API request, or 2 with -positions")
	maxRequests := flag.Int("max-requests", 800,
		"most API requests to send in any 24 hours; TransLink allows 1000 per key per day, shared by everything using the key")
	positions := flag.Bool("positions", false,
		"also poll vehicle positions; this doubles the requests per poll, so raise -interval to 4m or more")
	recordDir := flag.String("record", "",
		"if set, save every raw feed payload under this directory")
	flag.Parse()

	if *interval <= 0 || *maxRequests <= 0 {
		log.Fatal("-interval and -max-requests must be positive")
	}
	requestsPerPoll := 1
	if *positions {
		requestsPerPoll = 2
	}
	if perDay := requestsPerPoll * int(24*time.Hour / *interval); perDay > *maxRequests {
		log.Printf("warning: -interval %v needs %d requests a day but -max-requests is %d; "+
			"polls will be skipped once the budget is spent", *interval, perDay, *maxRequests)
	}

	// The key comes only from the environment so it never sits in the repo.
	key := os.Getenv("TRANSLINK_API_KEY")
	if key == "" {
		log.Fatal("TRANSLINK_API_KEY is not set")
	}

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	// An empty DATABASE_URL falls back to the standard PG* environment variables.
	db, err := pgxpool.New(ctx, os.Getenv("DATABASE_URL"))
	if err != nil {
		log.Fatal("database: ", err)
	}
	defer db.Close()
	if err := db.Ping(ctx); err != nil {
		log.Fatal("database: ", err)
	}

	p := &poller{
		client:    &http.Client{Timeout: 15 * time.Second},
		db:        db,
		key:       key,
		budget:    &budget{limit: *maxRequests},
		positions: *positions,
	}
	if *recordDir != "" {
		p.rec = &recorder{dir: *recordDir}
		log.Printf("recording raw feeds to %s", *recordDir)
	}

	ticker := time.NewTicker(*interval)
	defer ticker.Stop()
	for {
		p.poll(ctx)
		select {
		case <-ctx.Done():
			log.Print("shutting down")
			return
		case <-ticker.C:
		}
	}
}
