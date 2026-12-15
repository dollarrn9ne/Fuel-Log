---
name: ev-charging
description: Track or record charging an electric car or plug-in hybrid in Fuel Log. Use when the user says they plugged in, started charging, are charging now, unplugged, finished charging, or wants to log a past charge, a charging receipt or a Supercharger session. Not for gas or diesel fill-ups.
---

# EV Charging

Choose the tool by when the charge happens:

- Charging now: "I just plugged in", "start charging", "I'm at a fast charger". Use the Start or Stop Charging tool with Start. Pass the charger type when the user says where they are (home, a public charger, a fast charger), and the battery level if they mention it.
- Finishing a session that's running: "I'm done charging", "unplugged", "stop charging". Use the Start or Stop Charging tool with Stop. That opens the finished charge ready to save in the app, so don't also call the Log EV Charge tool for it.
- A charge that already happened and wasn't timed: "I charged 40 kWh yesterday for $12". Use the Log EV Charge tool.

For Log EV Charge, the tool needs energy in kWh and the price per kWh. If the user gives the total cost and the energy, the price per kWh is the total divided by the energy; leave out any flat session fee first and pass it as the session fee. If the user gives a battery percentage change but not the energy, ask for the kWh rather than estimating it. A charge with no price, such as free charging at work, has a price of 0.

"Supercharger", "DC fast" and "rapid charger" are the DC fast charger type; a charger at work, a store or a garage is a public charger; the user's own charger or outlet is home.
