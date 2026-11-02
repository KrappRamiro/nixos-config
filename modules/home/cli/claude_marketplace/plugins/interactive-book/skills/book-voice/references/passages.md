# Voice passages

Excerpts are from *Fundamentals of Software Architecture* by Mark Richards and Neal Ford (O'Reilly), unless marked otherwise. Study them for how the sentences join. Never copy them into a book.

## The main reference: how sentences join

Chapter 8, chosen by the user:

> Identifying and managing logical components is a part of architectural thinking (see Chapter 2), so much so that we call this activity component-based thinking. Component-based thinking is seeing the structure of a system as a set of logical components, all interacting to perform certain business functions. It's at this level (not the class level) that an architect "sees" the system.

The concept gets its name in passing, the name opens the next sentence, the definition is a way of seeing, the sentence trails into a participle, and the last sentence takes its emphasis from its shape.

## Approved sample: the model for new chapters

Approved by the user. New chapters aim here.

> Turning a voltage into a percentage depends on knowing what dry and wet look like to one particular sensor, so much so that we give this pair of measurements its own name: a *calibration*. A calibration is a way of seeing a raw reading as a position between two known points, the driest and the wettest the sensor can report. It's only against those two points (never on its own) that a reading means anything at all.

## More joins

Naming after a failed search (Chapter 7):

> Failing to find a good measure of scope, we developed one. We call it architecture quantum.

Naming with a dry parenthetical inside (Chapter 7):

> We call an architecture "brittle" when a single implementation change can cause unexpected rippling side effects that break many other (ostensibly unrelated) things.

The term arrives at the end, then a colon defines it (Chapter 8):

> What the architect is concerned about in this step is cohesion: how, and how much, a component's operations interrelate.

A participle widens the sentence after a callback to an earlier image (Chapter 8):

> This step is meant to start filling those empty buckets, giving the components specific roles and responsibilities, as illustrated in Figure 8-9.

Each sentence continues the last, ending on a participle (Chapter 8):

> Less coupling between components or services makes a system more maintainable, easier to test, and less risky to deploy. It also increases the system's overall reliability, because changes impact fewer components, allowing fewer opportunities for error.

History folded into a definition (Chapter 8):

> In Greek mythology, the goddess Demeter produced all the grain for the entire world, but she had no idea what people did with it (feeding livestock, making bread, and so on). Demeter was effectively decoupled from the rest of the world.

Claim, reason, example (Chapter 8):

> However, we advise against this practice, because a physical architecture doesn't always show where the system's functionality is and how it all fits together. For example, in a physical architecture, payment-processing functionality may be spread across multiple services, making it difficult to see how it interacts with other parts of the system.

## Traits, one excerpt each

Opening with a question:

> The job "software architect" appears near the top of numerous lists of best jobs across the world. Yet when readers look at the other jobs on those lists (like nurse practitioner or finance manager), there's a clear career path for them. Why is there no path for software architects?

Ordered answer:

> First, the industry doesn't have a good definition of software architecture itself.

Opinion with a reason:

> Many organizations describe these features of software with a variety of terms, including nonfunctional requirements, but we dislike that term because it is self-denigrating.

History:

> That was a safe assumption a decade ago, when virtually all systems were monolithic.

Dry parenthetical:

> Libraries are usually compile-time dependencies (with notable exceptions like dynamic link libraries [DLLs] that were the bane of Windows users for many years).

Named list entry:

> They aren't physics. Many architecture characteristics in common usage have vague meanings.

## Grouped by craft

Analogy that opens a definition (Chapter 8):

> Think about the floor plan of a typical Western house, as illustrated in Figure 8-1. Notice the floor plan is made up of various rooms (such as a kitchen, bedrooms, bathrooms, a living room, an office, and so on), each serving a different purpose. These rooms represent the building blocks, the components, of the house.

Analogy carried over to the subject (Chapter 3):

> To use a physics analogy, software systems model complex systems, which tend toward entropy (or disorder). In a physical system, energy must be added to preserve order. The same is true for software systems: architects must constantly expend energy to ensure structural soundness, which won't happen by accident.

Opinion with some bite (Chapter 20):

> Calling something a "best practice" implies that the architect has a clear duty, anytime a particular situation arises, to utilize that practice. Calling it a better practice would at least brook some argument, but no, we call it the best practice, allowing architects to shut off their brains and always follow the same solution.

Plain stakes (Chapter 23):

> No matter how brilliant your technical ideas, if you can't convince managers to fund those ideas and developers to build them, your brilliance will never manifest.

Concrete advice with a human reason (Chapter 2):

> Once you check email, your morning is over and your day has started. Get your 20 minutes in while your mind is fresh and before distractions take over.

A story that lands on a lesson (Chapter 2):

> The company had noticed the rise of Windows, but the business market was still DOS...until it abruptly wasn't.

A sentence that lists real opposition (Chapter 25):

> ...almost every decision you make as a software architect will be challenged: by developers who think they know more, by other architects who think they have a better idea or way of approaching the problem, and by stakeholders who think your solution is too expensive or will take too much time.

## Earlier sample in Spanish

Approved by the user before the default language became English. It shows the voice in Spanish, for books with `language: es`. The English sample above outranks it where they differ.

> El sensor capacitivo de este proyecto entrega una tensión, y el firmware debe convertirla en un porcentaje que una persona pueda leer en el display. Cada unidad responde distinto, de modo que ninguna fórmula sirve para todas. Hay que medir el sensor seco, medirlo mojado y conservar ambos valores. A ese par lo llamamos *calibración*.
>
> La primera versión de nuestro firmware resolvía esto con una función suelta, que recibía la lectura y los dos límites como tres enteros (`u16`). Funcionaba, pero nada impedía pasar los límites invertidos. ¿Por qué debería compilar un programa con una calibración que sabemos imposible? Preferimos que no compile. Por ejemplo, si escribimos `Calibration::new(780, 2309)` en una constante, el compilador ejecuta la validación y frena el build antes de que el código llegue a la placa.

## Passages from finished books

Add passages here once the reader has approved them, each with the book it came from.
