package main

import (
	"io"

	"github.com/kradalby/kra/promrules"
)

const job = promrules.Job

var (
	lastSuccess = `ghdl_last_success_timestamp{` + job + `}`
	scrapeUp    = `up{` + job + `}`
)

var rules = []promrules.Rule{
	{
		// Per-source freshness: a source (github_release/dockerhub/ghcr) that
		// stops updating while the exporter is still up, e.g. the GHCR HTML
		// scrape breaking, goes stale after 36h (daily scrape plus margin).
		Alert:  "GhdlScrapeStale",
		Expr:   `time() - ` + lastSuccess + ` > 36 * 3600`,
		For:    "1h",
		Labels: promrules.Severity("warning"),
		Annotations: promrules.About("ghdl source {{ $labels.source }} is stale",
			"ghdl has not had a successful {{ $labels.source }} collection in over 36h. The source API or scrape may have broken."),
	},
	{
		// Canary against metric renames: exporter up but the health metric
		// gone (version bump, or no collection ever succeeded).
		Alert:  "GhdlMetricsMissing",
		Expr:   `absent(` + lastSuccess + `) and on() ` + scrapeUp + ` == 1`,
		For:    "15m",
		Labels: promrules.Severity("warning"),
		Annotations: promrules.About("ghdl is up but ghdl_last_success_timestamp is absent",
			"The ghdl metric names changed (version bump?), or no collection has ever succeeded. All ghdl freshness alerts are blind until fixed."),
	},
}

func runAlerts(w io.Writer, scrapeJob string) error {
	return promrules.Write(w, promrules.Bind("ghdl", scrapeJob, rules))
}
