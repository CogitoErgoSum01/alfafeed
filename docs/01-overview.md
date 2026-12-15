# Overview

News Hub is an RSS reader for KOReader: fetch feeds, cache articles offline, and read in a full-height, card-based UI.

Flow: load OPML → fetch feeds → cache thumbnails → list cards (views, filters, order) → open reader (minutes-to-read, font/size, images).

Every feed is a standard RSS/Atom URL; fetch honors timeout and skips dead feeds so one failure never blocks the list.
