# IK.AI

IK.AI is a private Claude chat client for iPhone, iPad, Mac and Apple Watch. It talks to its own claude-hub server at `ikai.kireyeu.dev`: chats live on the server and are the same on every device. It is a separate app from AK.AI and installs next to it on the same iPhone and Mac.

Distributed through TestFlight only. Free, never sold.

## Origin and licences

IK.AI is built on [Enchanted](https://github.com/gluonfield/enchanted) by Augustinas Malinauskas and contributors, licensed under the Apache License 2.0 (see `LICENSE`). Files taken from Enchanted keep their original headers; files changed for it say so in their header (“Modified for Akai”). IK.AI is not affiliated with or endorsed by the Enchanted authors.

The app shows the full licence texts of Enchanted and of every third-party package it uses under Settings → Licences.

## Building and shipping

The code lives in [akireev13/ikai](https://github.com/akireev13/ikai). To ship a build, push to `main`, then run the TestFlight workflow (Actions → TestFlight → Run workflow). Details are in `docs/setup.md`.
