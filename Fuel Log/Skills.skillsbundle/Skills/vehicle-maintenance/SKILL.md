---
name: vehicle-maintenance
description: Handle car maintenance in Fuel Log. Use when the user says they had a service done (oil change, tire rotation, brakes, battery, inspection), asks when service is next due, or wants a reminder to service something every so many miles, kilometers or months. Not for fuel fill-ups or charging.
---

# Vehicle Maintenance

There are three kinds of request.

A service was done ("I got an oil change today at 48,200 miles"): use the Log Service Visit tool. Logging the service restarts the matching maintenance schedule, so don't also change the schedule. The tool needs the cost and the odometer reading; if the user didn't say them, ask. A free service has a cost of 0.

A question about what's due ("when's my next oil change?", "is anything due?"): for the single most urgent item, the Get Vehicle Status tool is enough. For a specific service or a full list, use the Get Maintenance Schedules tool and answer from the schedule that matches.

A new or changed reminder ("remind me to rotate the tires every 7,500 miles"): use the Set Maintenance Schedule tool right away; don't list the schedules first. Give the schedule a short title-case name for the service, such as "Tire Rotation" for "rotate the tires" or "Oil Change" for "change the oil". The tool matches an existing schedule with the same name and asks before changing it, so a reminder the user already has is updated rather than duplicated. Pass distances in the vehicle's odometer unit; if the user uses the other unit, convert it (1 mile is 1.609 kilometers) and say so in your reply.
