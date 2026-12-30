###########################################################################
# Shows a translation to the left of the text in the browser, with a      #
# choice when there are several.                                          #
#                                                                         #
# Each translation is one UTF-8 JSON file in the "translations" folder of #
# the library, named corpus-author-work-name.json.  Only the files named  #
# for the open work are read.  The PHI and TLG databases are never        #
# changed.                                                                #
###########################################################################
package Diogenes::Translation;
use strict;
use warnings;
use File::Spec;
use Encode qw(encode);
use JSON::Tiny qw(decode_json);
use Diogenes::Apparatus;

sub dir { return File::Spec->catdir(Diogenes::Apparatus::library_dir(), 'translations') }

sub read_file
{
    my $file = shift;
    open my $fh, '<:raw', File::Spec->catfile(dir(), $file) or die "$!\n";
    local $/;
    my $bytes = <$fh>;
    $bytes =~ s/^\xef\xbb\xbf//;  # Windows editors may add a BOM
    my $data = decode_json($bytes);
    die "it has no list of passages\n"
        unless ref $data eq 'HASH' and ref $data->{passages} eq 'ARRAY';
    return $data;
}

# Returns the readable translations of this work, and the problems met, so
# that a mistake in one file never prevents the others from showing.
sub translations
{
    my ($corpus, $author, $work) = @_;
    my (@translations, @problems);
    opendir(my $dh, dir()) or return (\@translations, \@problems);
    for my $file (sort readdir $dh)
    {
        next unless $file =~ m/^([a-z]+)-(\w+)-(\w+)-.+\.json$/i;
        next unless lc $1 eq lc $corpus
            and Diogenes::Apparatus::same_number($2, $author)
            and Diogenes::Apparatus::same_number($3, $work);
        my $data = eval {
            Diogenes::Apparatus::cached(lc "$corpus-$author-$work",
                File::Spec->catfile(dir(), $file), sub { read_file($file) })
        };
        if ($@)
        {
            my $why = $@;
            $why =~ s/ at \S+ line \d+\.?\s*$//;
            warn "Translation file $file: $why\n";
            push @problems, "$file could not be read: $why";
            next;
        }
        ($data->{id} = $file) =~ s/\.json$//i;
        push @translations, $data;
    }
    closedir $dh;
    return (\@translations, \@problems);
}

# The lines on screen that a passage covers.  Unlike an entry of an
# apparatus, a passage may begin before the first line and end after the last.
# $shown is a list of citations, each with its parts, and $first and $last are
# the parts of the lowest and the highest.  Most passages of a long work lie
# outside these, and need no further comparison.
sub lines_covered
{
    my ($passage, $shown, $first, $last) = @_;
    my $compare = \&Diogenes::Apparatus::compare_parts;
    my $from = $passage->{from_parts} ||= Diogenes::Apparatus::cit_parts($passage->{from});
    return if $compare->($from, $last) > 0;
    my $to = defined $passage->{to}
        ? ($passage->{to_parts} ||= Diogenes::Apparatus::cit_parts($passage->{to})) : $from;
    return if $compare->($to, $first) < 0;
    return map { $_->[0] } grep { $compare->($_->[1], $from) >= 0 and
                                  $compare->($_->[1], $to) <= 0 } @$shown;
}

# _word_ is italic, and [^1] stands for the first note of the passage.
sub rich
{
    my ($str, $notes) = @_;
    $str = Diogenes::Apparatus::html($str);
    $str =~ s/\b_([^_]+)_\b/<i>$1<\/i>/g;
    $str =~ s/\n+/<br>/g;
    my @notes = ref $notes eq 'ARRAY' ? @$notes : ();
    $str =~ s{\[\^(\d+)\]}{
        my $note = $1 ? $notes[$1 - 1] : undef;
        defined $note ? '<sup class="tr-note" title="'
            . Diogenes::Apparatus::html($note) . '">note</sup>' : '' }ge;
    return $str;
}

sub print_panel
{
    my ($corpus, $author, $work, $cits) = @_;
    my ($translations, $problems) = translations($corpus, $author, $work);
    return unless @$translations or @$problems;

    my (%seen, @shown);
    for my $cit (map { Diogenes::Apparatus::normalize($_) } @{ $cits || [] })
    {
        push @shown, $cit unless $cit eq '' or $seen{$cit}++;
    }
    my @lines = map { [$_, Diogenes::Apparatus::cit_parts($_)] } @shown;
    my ($first, $last) = (sort { Diogenes::Apparatus::compare_parts($a, $b) }
                          map { $_->[1] } @lines)[0, -1];
    my $html = \&Diogenes::Apparatus::html;

    print '<style>', Diogenes::Apparatus::asset('translation.css'), '</style>',
        '<div id="translation"><div id="translation-bar">',
        '<a id="translation-hide" href="#">Hide</a><b>Translation</b>';
    for my $tr (@$translations)
    {
        print ' <label title="', $html->($tr->{title}),
            '"><input type="radio" form="none" name="tr-choice" class="tr-choice" value="', $html->($tr->{id}), '"> ',
            $html->($tr->{short} || $tr->{id}), '</label>';
    }
    print '</div>';
    print '<div class="tr-problem">', $html->($_), '</div>' for @$problems;

    for my $tr (@$translations)
    {
        my $id = $html->($tr->{id});
        print qq{<div class="tr-edition" data-edition="$id" hidden><div class="tr-title">},
            $html->($tr->{short} || $tr->{id}), '</div>';
        my $found = 0;
        for my $passage (@lines ? @{ $tr->{passages} } : ())
        {
            next unless ref $passage eq 'HASH' and defined $passage->{from};
            my @covered = lines_covered($passage, \@lines, $first, $last) or next;
            $found++;
            print '<p class="tr-passage" data-lines="', $html->(join ' ', @covered), '"><b>',
                $html->(Diogenes::Apparatus::normalize($passage->{from})), '</b> ',
                rich($passage->{text}, $passage->{notes});
            my $vol = $passage->{pdf_volume} || 1;
            print qq{ <a class="tr-pdf" title="Open the printed page" href="translation-pdf/$id/$vol.pdf#page=$1">p.</a>}
                if defined Diogenes::Apparatus::pdf_name($tr, $vol) and ($passage->{pdf_page} || '') =~ m/^(\d+)$/;
            print '</p>';
        }
        if (Diogenes::Apparatus::outside_coverage($tr->{coverage}, @shown))
        {
            print '<p class="tr-coverage">Some of these lines have not been entered yet. Entered so far: ',
                $html->(join '; ', map { "$_->[0] to $_->[1]" } @{ $tr->{coverage} }), '.</p>';
        }
        elsif (not $found)
        {
            print '<p class="tr-coverage">Nothing for these lines.</p>';
        }
        print '<p class="tr-coverage">', $html->($tr->{credit}), '</p>' if $tr->{credit};
        print '</div>';
    }
    print '</div><a id="translation-show" href="#">Show translation</a>',
        '<script>', Diogenes::Apparatus::asset('translation.js'), '</script>';
}

# The path of a PDF of a translation, or undef.  The id comes from a URL, so
# it is only ever compared with the names of files that exist.
sub pdf_path
{
    my ($id, $vol) = @_;
    opendir(my $dh, dir()) or return undef;
    my ($file) = grep { m/^(.*)\.json$/i and $1 eq $id } readdir $dh;
    closedir $dh;
    return undef unless defined $file;
    my $data = eval { read_file($file) } or return undef;
    my $name = Diogenes::Apparatus::pdf_name($data, $vol || 1);
    return undef unless defined $name;
    # Perl's file functions on Windows take names in the local code page.
    $name = encode($Diogenes::Base::code_page || 'UTF-8', $name);
    return $name if File::Spec->file_name_is_absolute($name);
    for my $dir (File::Spec->catdir(Diogenes::Apparatus::library_dir(), 'pdf'), dir())
    {
        my $path = File::Spec->catfile($dir, $name);
        return $path if -e $path;
    }
    return undef;
}

1;
