#pragma once

// Debug scenario ("sandbox") definitions and the title screen selection pane.
// See doc/sandbox.md. The runtime side lives in source/client/StarDebugScenario.*.

#include "StarPane.hpp"
#include "StarJson.hpp"

namespace Star {

STAR_CLASS(ListWidget);
STAR_CLASS(DebugScenarioSelectPane);

STAR_EXCEPTION(DebugScenarioException, StarException);

// One `.debugscenario` asset as seen by the selection screen.
struct DebugScenarioListing {
  String path;           // asset path of the .debugscenario file
  Json definition;       // normalized definition, null if it failed to load
  Maybe<String> error;   // why it cannot be launched
};

// Fills in defaults, resolves relative asset paths against the definition's
// directory and validates the structure. Adds "path" (the asset path).
// Throws DebugScenarioException. Native binding names are checked at launch.
Json normalizeDebugScenario(Json const& definition, String const& path);

// Every .debugscenario asset (all asset sources, mods included), sorted by
// category, order, name. Broken files are listed with their error. Never throws.
List<DebugScenarioListing> scanDebugScenarios();

class DebugScenarioSelectPane : public Pane {
public:
  typedef function<void(Json const& definition)> LaunchCallback;

  DebugScenarioSelectPane(LaunchCallback launchCallback);

  // Rescans the assets and rebuilds the list.
  void refresh();

private:
  void selectionChanged();
  void showDetails(Maybe<DebugScenarioListing> const& listing);
  void launch();

  Json m_config;
  LaunchCallback m_launchCallback;
  ListWidgetPtr m_list;
  List<Maybe<DebugScenarioListing>> m_rows; // parallel to the list; nothing for category headers
  Maybe<DebugScenarioListing> m_selected;
};

}
