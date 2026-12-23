package main

import (
	"encoding/json"
	"testing"

	"github.com/kradalby/kra/promrules"
	"github.com/stretchr/testify/require"
)

// A rule on a metric ghdl does not export, or without its job, never fires right.
func TestAlertsQueryExportedMetrics(t *testing.T) {
	promrules.Check(t, promrules.Declared(t, "../..", "ghdl_", "../../cmd/dashboard"), rules)
}

// Whoever is paged opens the service dashboard to see what fired.
func TestAlertsWatchChartedMetrics(t *testing.T) {
	service, err := buildServiceDashboard()
	require.NoError(t, err)
	b, err := json.Marshal(service)
	require.NoError(t, err)

	var m struct {
		Panels []struct {
			Targets []struct{ Expr string } `json:"targets"`
		} `json:"panels"`
	}
	require.NoError(t, json.Unmarshal(b, &m))

	var exprs []string
	for _, p := range m.Panels {
		for _, target := range p.Targets {
			exprs = append(exprs, target.Expr)
		}
	}

	promrules.Charted(t, exprs, rules)
}
