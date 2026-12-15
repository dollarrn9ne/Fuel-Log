---
name: log-fill-up
description: Record a gas or diesel fill-up in Fuel Log. Use when the user says they filled up, got gas, bought fuel, refueled or topped off, or reads out a fuel receipt or pump display. Not for charging an electric car or plug-in hybrid, and not for oil changes or other service.
---

# Log a Fill-Up

Use the Log Fill-Up tool. It needs the volume and the price per gallon or liter, in the vehicle's own units and currency.

People usually say two of volume, price per unit and total cost. Work out the missing one before calling the tool: price per unit is the total divided by the volume, and volume is the total divided by the price per unit. Round the price to three decimals and the volume to two. If the user gives only one of the three, ask for another; don't guess a price.

If the user names a station, pass it as the location, without words like "the" or "station" around it. Pass the odometer only when the user says it.

A fill-up is a full tank unless the user says otherwise. "Topped off", "filled it up" and "full tank" are full; "put in $20", "half a tank" or "just a few gallons" are not, so turn Full Tank off for those. Fuel economy is only measured between full tanks, so this matters.

If the user has more than one vehicle and doesn't say which, the tool uses the one on the dashboard; mention which vehicle the fill-up went to in your reply. For a plug-in hybrid, a fill-up at the pump is fuel; only a charge goes to the Log EV Charge tool.

Log each fill-up once. If the user repeats details for one already logged in this conversation, ask whether it's a second fill-up before logging again.
