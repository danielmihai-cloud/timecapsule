<?php

namespace App\Http\Controllers;

use App\Http\Requests\StoreCapsuleRequest;
use App\Models\Capsule;
use App\Services\CapsuleStorage;
use App\Services\EventPublisher;
use App\Services\Mailer;
use App\Services\SesMailer;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;
use Illuminate\View\View;
use Throwable;

class CapsuleController extends Controller
{
    public function __construct(
        private CapsuleStorage $storage,
        private Mailer $mailer,
        private EventPublisher $events,
        private SesMailer $ses,
    ) {}

    /** GET / — the current user's capsules, the soonest to open first. */
    public function index(): View
    {
        $capsules = Capsule::where('user_id', Auth::id())
            ->orderBy('open_at')
            ->orderBy('id')
            ->get();

        return view('capsules.index', ['capsules' => $capsules]);
    }

    /** GET /capsules/new */
    public function create(): View
    {
        return view('capsules.create', ['values' => []]);
    }

    /** POST /capsules — validation happens in StoreCapsuleRequest before we get here. */
    public function store(StoreCapsuleRequest $request): RedirectResponse
    {
        $user = Auth::user();
        $data = $request->validated();

        $capsule = new Capsule([
            'user_id' => $user->id,
            'title' => $data['title'],
            'message' => $data['message'],
            'open_at' => $request->openAt(), // UTC, see StoreCapsuleRequest::openAt()
            'is_public' => $request->boolean('is_public'),
            'recipient_email' => $data['recipient_email'] ?? null,
        ]);

        $file = $request->file('attachment');
        if ($file !== null) {
            $capsule->file_path = $this->storage->save($file);
            $capsule->file_name = mb_substr($file->getClientOriginalName(), 0, 255);
            $capsule->file_mime = $file->getMimeType();
        }

        $capsule->save();

        $openAt = $capsule->open_at->format('j M Y, H:i').' UTC';

        $recipient = $capsule->recipient_email ?: $user->email;
        $warning = null;

        if ($this->events->enabled()) {
            // Only publish the event and answer at once: the Lambda function timecapsule-dev-mailer
            // writes the email later (see docs/events.md). If publishing fails, the capsule stays sealed.
            try {
                $this->events->capsuleSealed($capsule, $recipient);
            } catch (Throwable $e) {
                report($e);
                $warning = 'The capsule is sealed, but the confirmation email could not be queued.';
            }
        } else {
            // Local development without AWS: the old simulated mail, the request waits MAIL_DELAY_SECONDS.
            $this->mailer->send(
                $capsule,
                $recipient,
                "Capsule \"{$capsule->title}\" was sealed for you until {$openAt}."
            );
        }

        if ($this->ses->enabled()) {
            // A real email through Amazon SES. If it fails, the capsule stays sealed and the user is told.
            try {
                $this->ses->capsuleSealed($capsule, $recipient);
            } catch (Throwable $e) {
                report($e);
                $warning = trim(($warning ?? '').' The capsule is sealed, but the confirmation email could not be sent.');
            }
        }

        $redirect = redirect("/capsules/{$capsule->id}")->with('success', 'Capsule sealed.');

        return $warning === null ? $redirect : $redirect->with('warning', $warning);
    }

    /** GET /capsules/{id} — sealed or opened view. Viewing never opens a capsule. */
    public function show(Capsule $capsule): View
    {
        $user = Auth::user();
        abort_unless($capsule->isVisibleTo($user), 404);

        return view('capsules.show', [
            'capsule' => $capsule,
            'isOwner' => $capsule->isOwnedBy($user),
        ]);
    }

    /** GET /capsules/{id}/file — redirect to a presigned S3 URL of the attachment (see CapsuleStorage::stream()). */
    public function file(Request $request, Capsule $capsule): RedirectResponse
    {
        abort_unless($capsule->isVisibleTo(Auth::user()) && $capsule->hasFile(), 404);
        // Only the owner can get here with a sealed capsule: the content stays secret until it opens.
        abort_unless($capsule->isOpened(), 403, 'This capsule is still sealed.');

        return $this->storage->stream(
            $capsule->file_path,
            $capsule->file_name,
            $capsule->file_mime,
            $request->boolean('download'),
        );
    }

    /** POST /capsules/{id}/delete — owner only; removes the file too. */
    public function destroy(Capsule $capsule): RedirectResponse
    {
        abort_unless($capsule->isOwnedBy(Auth::user()), 404);

        if ($capsule->hasFile()) {
            $this->storage->delete($capsule->file_path);
        }
        $capsule->delete(); // its notifications are deleted by the database (ON DELETE CASCADE)

        return redirect('/')->with('success', 'Capsule deleted.');
    }
}
