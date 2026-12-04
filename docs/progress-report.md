# IE 310 Project Proposal

## When Do You Go For It on 4th Down?

**Felix Bento**

## Project Overview

Football has a type of play that is not seen in almost any other sport: the punt. In no other sport do you regularly and intentionally "give up" on an offensive scoring opportunity in order to avoid the consequences of failing. It is a really interesting example of game theory, and like most game theory questions, its optimal answer is not always obvious.

I would like to create a tool that takes the situation of a football game and determines whether it is actually the correct decision to punt the ball.

## Objective

Be able to input a football game state (on 4th down) and receive an output indicating the most optimal decision: **Punt, Kick, or Go for It.**

The tool will use techniques learned in the IE 310 course and will be published on GitHub.

## Scope of Work

- Use the open-source [nflverse](https://nflverse.nflverse.com/) dataset, which contains play-by-play data from every game since 1999.
- Use data manipulation tools to isolate only plays on 4th down.
- Bin the data by parameters (time remaining, yards to go, field position, score difference, etc.) and use those groupings to calculate the probability of each play outcome based on the decision taken.
- Use the same data to calculate the resulting win percentage for each outcome based on the resulting game parameters.
- Combine this data and write a program that determines the optimal decision based on the inputted game parameters.

## Project Timeline

The following timeline outlines the five major project stages, working toward the December 14, 2026 deadline.

| Step | Dates | Task |
|---|---|---|
| 1 | Dec. 1–2 | Data Collection and Exploration |
| 2 | Dec. 7-8 | Data Cleaning and Preparation |
| 3 | Dec. 9-10 | Statistical Analysis and Probabilities |
| 4 | Dec. 11-12 | Algorithm Development and Testing |
| 5 | Dec. 13–14 | Documentation and Final Submission |

**Project Deadline: December 14, 2026**

## Status Write-Up

So far ive confirmed that the NFLVerse Data works and that it can be manipulated with R. Im working on trying to get it working in something like SQL, however if not most of the concepts we discussed with data cleaning and binning will work just as well in R. I have a few final Projects due by Monday that I will be focused on, but I am confident I will be able to finish this project before the December 14th Due date.

## Red Flags

There are many ways to determine Win Probability / Score Added, it is not a concrete science.

## Next steps

Research the best way of finding out Probabilities
Find the best ways to bin the data
Create an Interactive app for the decision tool